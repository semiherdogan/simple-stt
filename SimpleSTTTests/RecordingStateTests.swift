import Testing
@testable import SimpleSTT

struct RecordingStateTests {
    private static let message = "boom"

    private static let allStates: [RecordingState] = [
        .idle, .recording, .processing, .inserting,
        .completed(.inserted), .completed(.copiedToClipboard), .cancelled, .failed(message: message),
    ]

    private static let allEvents: [RecordingState.Event] = [
        .startRecording, .stopRecording, .transcriptionSucceeded,
        .insertionFinished(.inserted), .cancel, .fail(message: message), .reset,
    ]

    private static let validTransitions: [(RecordingState, RecordingState.Event, RecordingState)] = [
        (.idle, .startRecording, .recording),
        (.recording, .stopRecording, .processing),
        (.recording, .cancel, .cancelled),
        (.recording, .fail(message: message), .failed(message: message)),
        (.processing, .transcriptionSucceeded, .inserting),
        (.processing, .cancel, .cancelled),
        (.processing, .fail(message: message), .failed(message: message)),
        (.inserting, .insertionFinished(.inserted), .completed(.inserted)),
        (.inserting, .insertionFinished(.copiedToClipboard), .completed(.copiedToClipboard)),
        (.inserting, .fail(message: message), .failed(message: message)),
        (.completed(.inserted), .reset, .idle),
        (.completed(.copiedToClipboard), .reset, .idle),
        (.completed(.inserted), .startRecording, .recording),
        (.cancelled, .reset, .idle),
        (.failed(message: message), .reset, .idle),
        (.completed(.copiedToClipboard), .startRecording, .recording),
        (.cancelled, .startRecording, .recording),
        (.failed(message: message), .startRecording, .recording),
    ]

    @Test(arguments: validTransitions)
    func validTransition(from: RecordingState, event: RecordingState.Event, to: RecordingState) {
        #expect(from.next(on: event) == to)
    }

    @Test func everyOtherTransitionIsInvalid() {
        for state in Self.allStates {
            for event in Self.allEvents {
                let isValid = Self.validTransitions.contains { $0.0 == state && $0.1 == event }
                if !isValid {
                    #expect(state.next(on: event) == nil, "\(state) on \(event)")
                }
            }
        }
    }

    @Test(arguments: [RecordingState.recording, .processing, .inserting])
    func startWhileBusyIsInvalid(state: RecordingState) {
        #expect(state.next(on: .startRecording) == nil)
    }

    @Test func overlayTextLabels() {
        #expect(RecordingState.idle.overlayText == nil)
        #expect(RecordingState.recording.overlayText == nil)
        #expect(RecordingState.processing.overlayText == "Transcribing")
        #expect(RecordingState.inserting.overlayText == "Transcribing")
        #expect(RecordingState.completed(.inserted).overlayText == "Done")
        #expect(RecordingState.completed(.copiedToClipboard).overlayText == "Copied")
        #expect(RecordingState.cancelled.overlayText == "Cancelled")
        #expect(RecordingState.failed(message: "Some error").overlayText == nil)
    }
}
