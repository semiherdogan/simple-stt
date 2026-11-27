import Foundation
import Testing
@testable import SimpleSTT

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Behavior: Sendable {
        case respond(status: Int, body: Data)
        case fail(URLError.Code)
        case hang
    }

    struct Captured: Sendable {
        let method: String?
        let url: URL?
        let headers: [String: String]
        let body: Data
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var behavior: Behavior = .hang
    nonisolated(unsafe) private static var captured: Captured?

    static func configure(_ behavior: Behavior) {
        lock.withLock {
            self.behavior = behavior
            captured = nil
        }
    }

    static var lastRequest: Captured? { lock.withLock { captured } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.readBody(request)
        let current = Self.lock.withLock {
            Self.captured = Captured(
                method: request.httpMethod,
                url: request.url,
                headers: request.allHTTPHeaderFields ?? [:],
                body: body
            )
            return Self.behavior
        }
        switch current {
        case .respond(let status, let data):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .fail(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .hang:
            break
        }
    }

    override func stopLoading() {}

    private static func readBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: bufferSize)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

@Suite(.serialized)
struct OpenAICompatibleEngineTests {
    private static let endpoint = URL(string: "https://api.example.com/v1/audio/transcriptions")!
    private static let apiKey = "sk-secret"
    private static let model = "test-model"
    private static let request = TranscriptionRequest(audio: Data("AUDIO".utf8), filename: "a.wav", mimeType: "audio/wav")

    private func makeEngine(apiKey: String? = apiKey) -> OpenAICompatibleEngine {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return OpenAICompatibleEngine(
            configuration: .init(endpoint: Self.endpoint, model: Self.model, apiKey: apiKey),
            session: URLSession(configuration: configuration)
        )
    }

    private func json(_ text: String) -> Data {
        Data("{\"text\":\"\(text)\"}".utf8)
    }

    @Test func defaultSessionPinsTimeouts() {
        let configuration = OpenAICompatibleEngine.makeDefaultSession().configuration
        #expect(configuration.timeoutIntervalForRequest == OpenAICompatibleEngine.requestTimeout)
        #expect(configuration.timeoutIntervalForResource == OpenAICompatibleEngine.resourceTimeout)
        #expect(OpenAICompatibleEngine.requestTimeout == 60)
        #expect(OpenAICompatibleEngine.resourceTimeout == 300)
    }

    @Test func buildsExpectedRequest() async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine().transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(captured.method == "POST")
        #expect(captured.url == Self.endpoint)
        #expect(captured.headers["Authorization"] == "Bearer \(Self.apiKey)")
        #expect(captured.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=") == true)

        let body = String(decoding: captured.body, as: UTF8.self)
        #expect(body.contains("name=\"file\"; filename=\"a.wav\""))
        #expect(body.contains("Content-Type: audio/wav"))
        #expect(body.contains("AUDIO"))
        #expect(body.contains("name=\"model\"\r\n\r\n\(Self.model)\r\n"))
        #expect(body.components(separatedBy: "Content-Disposition").count == 3)
    }

    @Test(arguments: [nil, ""])
    func omitsAuthorizationWithoutKey(key: String?) async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine(apiKey: key).transcribe(Self.request)
        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(captured.headers["Authorization"] == nil)
    }

    @Test func parsesAndTrimsText() async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("  hello world \\n")))
        let result = try await makeEngine().transcribe(Self.request)
        #expect(result.text == "hello world")
    }

    @Test(arguments: [
        (401, TranscriptionError.authenticationFailed(status: 401)),
        (403, TranscriptionError.authenticationFailed(status: 403)),
        (404, TranscriptionError.notFound),
        (429, TranscriptionError.rateLimited),
        (500, TranscriptionError.providerUnavailable(status: 500)),
        (503, TranscriptionError.providerUnavailable(status: 503)),
        (400, TranscriptionError.unexpectedStatus(400)),
        (418, TranscriptionError.unexpectedStatus(418)),
    ])
    func mapsStatus(status: Int, expected: TranscriptionError) async {
        StubURLProtocol.configure(.respond(status: status, body: Data("{\"error\":\"x\"}".utf8)))
        await #expect(throws: expected) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func invalidJSON() async {
        StubURLProtocol.configure(.respond(status: 200, body: Data("not json".utf8)))
        await #expect(throws: TranscriptionError.invalidResponse) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func missingTextField() async {
        StubURLProtocol.configure(.respond(status: 200, body: Data("{\"other\":1}".utf8)))
        await #expect(throws: TranscriptionError.invalidResponse) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func emptyText() async {
        StubURLProtocol.configure(.respond(status: 200, body: json("   ")))
        await #expect(throws: TranscriptionError.emptyTranscription) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func timeoutMapping() async {
        StubURLProtocol.configure(.fail(.timedOut))
        await #expect(throws: TranscriptionError.timedOut) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func otherURLErrorMapping() async {
        StubURLProtocol.configure(.fail(.notConnectedToInternet))
        await #expect(throws: TranscriptionError.network(.notConnectedToInternet)) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func urlErrorCancelledBecomesCancellationError() async {
        StubURLProtocol.configure(.fail(.cancelled))
        await #expect(throws: CancellationError.self) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test func taskCancellationSurfacesAsCancellationError() async {
        StubURLProtocol.configure(.hang)
        let engine = makeEngine()
        let task = Task { try await engine.transcribe(Self.request) }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }
}
