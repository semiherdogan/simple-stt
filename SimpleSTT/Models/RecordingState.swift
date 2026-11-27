enum RecordingOutcome: Sendable, Equatable {
    case inserted
    case copiedToClipboard
}

enum RecordingState: Sendable, Equatable {
    case idle
    case recording
    case processing
    case inserting
    case completed(RecordingOutcome)
    case cancelled
    case failed(message: String)

    enum Event: Sendable, Equatable {
        case startRecording
        case stopRecording
        case transcriptionSucceeded
        case insertionFinished(RecordingOutcome)
        case cancel
        case fail(message: String)
        case reset
    }

    func next(on event: Event) -> RecordingState? {
        switch (self, event) {
        case (.idle, .startRecording):
            return .recording

        case (.recording, .stopRecording):
            return .processing
        case (.recording, .cancel), (.processing, .cancel):
            return .cancelled
        case (.recording, .fail(let message)), (.processing, .fail(let message)), (.inserting, .fail(let message)):
            return .failed(message: message)

        case (.processing, .transcriptionSucceeded):
            return .inserting

        case (.inserting, .insertionFinished(let outcome)):
            return .completed(outcome)

        case (.completed, .reset), (.cancelled, .reset), (.failed, .reset):
            return .idle
        case (.completed, .startRecording), (.cancelled, .startRecording), (.failed, .startRecording):
            return .recording

        default:
            return nil
        }
    }
}
