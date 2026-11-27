import Foundation
import Testing
@testable import SimpleSTT

struct TranscriptionEngineTests {
    private static let secretMarkers = ["sk-secret", "api.example.com", "Bearer", "{"]

    private static let allErrors: [TranscriptionError] = [
        .authenticationFailed(status: 401),
        .notFound,
        .rateLimited,
        .providerUnavailable(status: 503),
        .redirected,
        .requestRejected(promptSent: true),
        .requestRejected(promptSent: false),
        .unexpectedStatus(418),
        .invalidResponse,
        .emptyTranscription,
        .timedOut,
        .network(.notConnectedToInternet),
    ]

    @Test(arguments: allErrors)
    func descriptionIsShortAndSafe(error: TranscriptionError) throws {
        let description = try #require(error.errorDescription)
        #expect(!description.isEmpty)
        for marker in Self.secretMarkers {
            #expect(!description.contains(marker))
        }
    }

    @Test func requestAndResultAreValueTypes() {
        let request = TranscriptionRequest(audio: Data([1]), filename: "a.wav", mimeType: "audio/wav")
        #expect(request == TranscriptionRequest(audio: Data([1]), filename: "a.wav", mimeType: "audio/wav"))
        #expect(TranscriptionResult(text: "hi", duration: 1) == TranscriptionResult(text: "hi", duration: 1))
    }
}
