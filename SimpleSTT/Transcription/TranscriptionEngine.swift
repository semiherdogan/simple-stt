import Foundation

protocol TranscriptionEngine: Sendable {
    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionResult
}

struct TranscriptionRequest: Sendable, Equatable {
    let audio: RecordedAudio
}

struct TranscriptionResult: Sendable, Equatable {
    let text: String
    let duration: TimeInterval
}

enum TranscriptionError: Error, Equatable {
    case authenticationFailed(status: Int)
    case notFound
    case rateLimited
    case providerUnavailable(status: Int)
    case redirected
    case requestRejected(promptSent: Bool)
    case unexpectedStatus(Int)
    case invalidResponse
    case emptyTranscription
    case timedOut
    case network(URLError.Code)
    case languageUnsupported
    case onDeviceFailed
}

extension TranscriptionError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .authenticationFailed:
            "Authentication failed. Check your API key."
        case .notFound:
            "Transcription endpoint not found. Check the endpoint setting."
        case .rateLimited:
            "Too many requests. Try again shortly."
        case .providerUnavailable:
            "The transcription service is unavailable. Try again later."
        case .redirected:
            "The endpoint redirected the request. Check the endpoint and the access headers."
        case .requestRejected(let promptSent):
            promptSent
                ? "The provider rejected the request. Try clearing the prompt in Settings."
                : "The provider rejected the request. Check the model in Settings."
        case .unexpectedStatus:
            "The transcription service returned an unexpected status."
        case .invalidResponse:
            "The transcription service returned an invalid response."
        case .emptyTranscription:
            "No speech was recognized."
        case .timedOut:
            "The transcription request timed out."
        case .network:
            "A network error occurred."
        case .languageUnsupported:
            "This language is not available on device. Choose another in Settings."
        case .onDeviceFailed:
            "On-device transcription failed. Check the language in Settings."
        }
    }
}
