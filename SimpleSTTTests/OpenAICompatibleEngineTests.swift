import Foundation
import Testing
@testable import SimpleSTT

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Behavior: Sendable {
        case respond(status: Int, body: Data)
        case fail(URLError.Code)
        case hang
        case redirect(status: Int, to: URL)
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
    nonisolated(unsafe) private static var hostCounts: [String: Int] = [:]

    static func configure(_ behavior: Behavior) {
        lock.withLock {
            self.behavior = behavior
            captured = nil
            hostCounts = [:]
        }
    }

    static func requestCount(forHost host: String) -> Int {
        lock.withLock { hostCounts[host, default: 0] }
    }

    static var lastRequest: Captured? { lock.withLock { captured } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.readBody(request)
        let current = Self.lock.withLock {
            Self.hostCounts[request.url?.host() ?? "", default: 0] += 1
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
        case .redirect(let status, let target):
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: ["Location": target.absoluteString]
            )!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            // A declined redirect makes the real loader deliver the 3xx response itself.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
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
    private static let audio = RecordedAudio(pcm: Data("AUDIO!".utf8), sampleRate: AudioRecorder.targetSampleRate)
    private static let request = TranscriptionRequest(audio: audio)

    private func makeEngine(
        apiKey: String? = apiKey,
        headers: [HTTPHeaderField] = [],
        prompt: String? = nil
    ) -> OpenAICompatibleEngine {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return OpenAICompatibleEngine(
            configuration: .init(endpoint: Self.endpoint, model: Self.model, apiKey: apiKey, headers: headers, prompt: prompt),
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
        #expect(body.contains("name=\"file\"; filename=\"audio.wav\""))
        #expect(body.contains("Content-Type: audio/wav"))
        #expect(body.contains("AUDIO"))
        #expect(body.contains("name=\"model\"\r\n\r\n\(Self.model)\r\n"))
        #expect(body.components(separatedBy: "Content-Disposition").count == 3)
    }

    @Test func uploadsWAVEncodedPCMAsFilePart() async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine().transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(OpenAICompatibleEngine.audioFilename == "audio.wav")
        #expect(OpenAICompatibleEngine.audioMimeType == "audio/wav")
        let wav = WAVEncoder.encode(pcm: Self.audio.pcm, sampleRate: UInt32(Self.audio.sampleRate))
        let expectedPart = Data("name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
            + wav
            + Data("\r\n--".utf8)
        #expect(captured.body.range(of: expectedPart) != nil)
    }

    @Test(arguments: ["Ada, Kubernetes", "Şişli, İstanbul, çğıöü\nSecond line"])
    func sendsPromptPartVerbatim(prompt: String) async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine(prompt: prompt).transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        let expectedPart = Data("name=\"prompt\"\r\n\r\n".utf8) + Data(prompt.utf8) + Data("\r\n--".utf8)
        #expect(captured.body.range(of: expectedPart) != nil)
        let body = String(decoding: captured.body, as: UTF8.self)
        #expect(body.contains("name=\"model\"\r\n\r\n\(Self.model)\r\n"))
        #expect(body.contains("name=\"file\"; filename=\"audio.wav\""))
        #expect(body.components(separatedBy: "Content-Disposition").count == 4)
    }

    @Test(arguments: [nil, ""])
    func omitsPromptPartWhenNilOrEmpty(prompt: String?) async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine(prompt: prompt).transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        let body = String(decoding: captured.body, as: UTF8.self)
        #expect(!body.contains("name=\"prompt\""))
        #expect(body.components(separatedBy: "Content-Disposition").count == 3)
    }

    @Test(arguments: [nil, ""])
    func omitsAuthorizationWithoutKey(key: String?) async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        _ = try await makeEngine(apiKey: key).transcribe(Self.request)
        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(captured.headers["Authorization"] == nil)
    }

    @Test func sendsCustomHeaders() async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        let headers = [
            HTTPHeaderField(name: "X-Example-Id", value: "fake-id"),
            HTTPHeaderField(name: "X-Example-Token", value: "fake-token"),
        ]
        _ = try await makeEngine(headers: headers).transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(captured.headers["X-Example-Id"] == "fake-id")
        #expect(captured.headers["X-Example-Token"] == "fake-token")
        #expect(captured.headers["Authorization"] == "Bearer \(Self.apiKey)")
    }

    @Test func customHeaderDoesNotOverrideEngineHeaders() async throws {
        StubURLProtocol.configure(.respond(status: 200, body: json("hello")))
        let headers = [
            HTTPHeaderField(name: "authorization", value: "fake-override"),
            HTTPHeaderField(name: "CONTENT-TYPE", value: "text/plain"),
        ]
        _ = try await makeEngine(headers: headers).transcribe(Self.request)

        let captured = try #require(StubURLProtocol.lastRequest)
        #expect(captured.headers["Authorization"] == "Bearer \(Self.apiKey)")
        #expect(captured.headers["Content-Type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        #expect(!captured.headers.values.contains("fake-override"))
        #expect(!captured.headers.values.contains("text/plain"))
    }

    @Test func redirectBlockerRefusesRedirects() async throws {
        let blocker = OpenAICompatibleEngine.RedirectBlocker()
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: Self.endpoint)
        let target = URL(string: "https://login.example.com/")!
        let response = try #require(HTTPURLResponse(
            url: Self.endpoint,
            statusCode: 302,
            httpVersion: nil,
            headerFields: ["Location": target.absoluteString]
        ))
        let redirected = await blocker.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: target)
        )
        #expect(redirected == nil)
        session.invalidateAndCancel()
    }

    @Test(arguments: [302, 307])
    func redirectIsRefusedWithoutResendingToTarget(status: Int) async throws {
        let target = try #require(URL(string: "https://login.example.net/v1/audio/transcriptions"))
        let targetHost = try #require(target.host())
        let sourceHost = try #require(Self.endpoint.host())
        StubURLProtocol.configure(.redirect(status: status, to: target))
        let headers = [HTTPHeaderField(name: "X-Example-Token", value: "fake-token")]

        await #expect(throws: TranscriptionError.redirected) {
            try await makeEngine(headers: headers).transcribe(Self.request)
        }
        #expect(StubURLProtocol.requestCount(forHost: sourceHost) == 1)
        #expect(StubURLProtocol.requestCount(forHost: targetHost) == 0)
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
        (301, TranscriptionError.redirected),
        (302, TranscriptionError.redirected),
        (307, TranscriptionError.redirected),
        (418, TranscriptionError.unexpectedStatus(418)),
    ])
    func mapsStatus(status: Int, expected: TranscriptionError) async {
        StubURLProtocol.configure(.respond(status: status, body: Data("{\"error\":\"x\"}".utf8)))
        await #expect(throws: expected) {
            try await makeEngine().transcribe(Self.request)
        }
    }

    @Test(arguments: [400, 422], ["Ada, Kubernetes", nil])
    func rejectedRequestReportsPromptPresence(status: Int, prompt: String?) async {
        StubURLProtocol.configure(.respond(status: status, body: Data("{\"error\":\"x\"}".utf8)))
        await #expect(throws: TranscriptionError.requestRejected(promptSent: prompt != nil)) {
            try await makeEngine(prompt: prompt).transcribe(Self.request)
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
