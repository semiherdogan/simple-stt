import Foundation
import Testing
@testable import SimpleSTT

struct EndpointResolverTests {
    private static let expected = "https://api.example.com/v1/audio/transcriptions"

    @Test(arguments: [
        "https://api.example.com/v1",
        "https://api.example.com/v1/",
        "https://api.example.com/v1///",
        "  https://api.example.com/v1  ",
        "\n https://api.example.com/v1/ \t",
        "https://api.example.com/v1/audio/transcriptions",
        "https://api.example.com/v1/audio/transcriptions/",
        "  https://api.example.com/v1/audio/transcriptions  ",
    ])
    func resolvesToTranscriptionURL(input: String) throws {
        #expect(try EndpointResolver.resolve(input).absoluteString == Self.expected)
    }

    @Test func neverAppendsTwice() throws {
        let url = try EndpointResolver.resolve(Self.expected)
        #expect(url.absoluteString.components(separatedBy: "/audio/transcriptions").count == 2)
    }

    @Test(arguments: ["", "   ", "garbage", "not a url", "://nohost", "https://"])
    func rejectsInvalid(input: String) {
        #expect(throws: EndpointError.invalidURL) {
            try EndpointResolver.resolve(input)
        }
    }

    @Test func rejectsInsecureRemoteHttp() {
        #expect(throws: EndpointError.insecureScheme) {
            try EndpointResolver.resolve("http://example.com")
        }
    }

    @Test func rejectsOtherSchemes() {
        #expect(throws: EndpointError.invalidURL) {
            try EndpointResolver.resolve("ftp://example.com/v1")
        }
    }

    @Test(arguments: [
        "http://localhost:8080/v1",
        "http://127.0.0.1:8080/v1",
        "http://[::1]:8080/v1",
    ])
    func acceptsLocalHttp(input: String) throws {
        let url = try EndpointResolver.resolve(input)
        #expect(url.path.hasSuffix("/v1/audio/transcriptions"))
        #expect(url.scheme == "http")
    }
}
