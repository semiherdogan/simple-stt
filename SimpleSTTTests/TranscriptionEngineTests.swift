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
        .languageUnsupported,
        .onDeviceFailed,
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
        let audio = RecordedAudio(pcm: Data([1, 2]), sampleRate: AudioRecorder.targetSampleRate)
        #expect(TranscriptionRequest(audio: audio) == TranscriptionRequest(audio: audio))
        #expect(TranscriptionResult(text: "hi", duration: 1) == TranscriptionResult(text: "hi", duration: 1))
    }
}
