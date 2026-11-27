import Foundation

struct OpenAICompatibleEngine: TranscriptionEngine {
    struct Configuration: Sendable, Equatable {
        let endpoint: URL
        let model: String
        let apiKey: String?
        var headers: [HTTPHeaderField] = []
        var prompt: String?
    }

    // A redirected POST turns into a GET and would forward credentials to another host, so 3xx is delivered as is.
    final class RedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }
    }

    // Request timeout bounds idle time without data; resource timeout bounds uploading and transcribing a long recording.
    static let requestTimeout: TimeInterval = 60
    static let resourceTimeout: TimeInterval = 300

    static let audioFilename = "audio.wav"
    static let audioMimeType = "audio/wav"

    private enum HTTP {
        static let postMethod = "POST"
        static let contentTypeHeader = "Content-Type"
        static let authorizationHeader = "Authorization"
        static let bearerPrefix = "Bearer "
    }

    private enum Status {
        static let successRange = 200..<300
        static let redirectRange = 300..<400
        static let badRequest = 400
        static let unauthorized = 401
        static let forbidden = 403
        static let notFound = 404
        static let unprocessableContent = 422
        static let tooManyRequests = 429
        static let serverErrorRange = 500..<600
    }

    private enum Field {
        static let file = "file"
        static let model = "model"
        static let prompt = "prompt"
    }

    private struct ResponseBody: Decodable {
        let text: String
    }

    private let configuration: Configuration
    private let session: URLSession
    private let redirectBlocker = RedirectBlocker()

    init(configuration: Configuration, session: URLSession = OpenAICompatibleEngine.makeDefaultSession()) {
        self.configuration = configuration
        self.session = session
    }

    static func makeDefaultSession() -> URLSession {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = requestTimeout
        sessionConfiguration.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: sessionConfiguration)
    }

    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionResult {
        let urlRequest = makeURLRequest(for: request)
        let started = Date()

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest, delegate: redirectBlocker)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw TranscriptionError.timedOut
            default: throw TranscriptionError.network(error.code)
            }
        }

        guard let http = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse
        }
        try Self.validate(status: http.statusCode, promptSent: promptToSend != nil)

        guard let body = try? JSONDecoder().decode(ResponseBody.self, from: data) else {
            throw TranscriptionError.invalidResponse
        }
        let text = body.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranscriptionError.emptyTranscription }
        return TranscriptionResult(text: text, duration: Date().timeIntervalSince(started))
    }

    private func makeURLRequest(for request: TranscriptionRequest) -> URLRequest {
        var form = MultipartFormData()
        form.addField(name: Field.model, value: configuration.model)
        if let prompt = promptToSend {
            form.addField(name: Field.prompt, value: prompt)
        }
        let wav = WAVEncoder.encode(pcm: request.audio.pcm, sampleRate: UInt32(request.audio.sampleRate))
        form.setFile(name: Field.file, filename: Self.audioFilename, mimeType: Self.audioMimeType, data: wav)

        var urlRequest = URLRequest(url: configuration.endpoint)
        urlRequest.httpMethod = HTTP.postMethod
        urlRequest.setValue(form.contentType, forHTTPHeaderField: HTTP.contentTypeHeader)
        if let key = configuration.apiKey, !key.isEmpty {
            urlRequest.setValue(HTTP.bearerPrefix + key, forHTTPHeaderField: HTTP.authorizationHeader)
        }
        for header in configuration.headers where urlRequest.value(forHTTPHeaderField: header.name) == nil {
            urlRequest.setValue(header.value, forHTTPHeaderField: header.name)
        }
        urlRequest.httpBody = form.body
        return urlRequest
    }

    private var promptToSend: String? {
        guard let prompt = configuration.prompt, !prompt.isEmpty else { return nil }
        return prompt
    }

    private static func validate(status: Int, promptSent: Bool) throws {
        switch status {
        case Status.successRange:
            return
        case Status.redirectRange:
            throw TranscriptionError.redirected
        case Status.badRequest, Status.unprocessableContent:
            throw TranscriptionError.requestRejected(promptSent: promptSent)
        case Status.unauthorized, Status.forbidden:
            throw TranscriptionError.authenticationFailed(status: status)
        case Status.notFound:
            throw TranscriptionError.notFound
        case Status.tooManyRequests:
            throw TranscriptionError.rateLimited
        case Status.serverErrorRange:
            throw TranscriptionError.providerUnavailable(status: status)
        default:
            throw TranscriptionError.unexpectedStatus(status)
        }
    }
}
