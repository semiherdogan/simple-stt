import Foundation
import Observation

protocol AudioRecording: AnyObject {
    func start() throws
    func stop() throws -> RecordedAudio
    func cancel()
    func setInterruptionHandler(_ handler: (@Sendable () -> Void)?)
}

@MainActor
protocol TranscriptionEngineProviding: AnyObject {
    func validateConfiguration() throws
    // A nil language means the default language setting.
    func makeEngine(language: String?) throws -> any TranscriptionEngine
}

enum DictationCommand: Sendable, Equatable {
    case start(language: String?)
    case changeLanguage(String?)
    case finish
    case cancel
    case escape
}

@MainActor
protocol TextInserting: AnyObject {
    func insert(_ text: String, pasteAllowed: Bool) throws -> RecordingOutcome
    func copyToClipboard(_ text: String) throws
}

@MainActor
protocol FrontmostApplicationProviding: AnyObject {
    var frontmostProcessIdentifier: pid_t? { get }
}

@MainActor
protocol MicrophoneAuthorizationProviding: AnyObject {
    var isMicrophoneAuthorized: Bool { get }
    func requestMicrophoneAccessIfNeeded()
}

enum DictationError: LocalizedError {
    case microphoneNotAuthorized
    case microphoneChanged

    var errorDescription: String? {
        switch self {
        case .microphoneChanged:
            "The microphone changed during recording. Try again."
        case .microphoneNotAuthorized:
            "Microphone access is not granted. Allow SimpleSTT in System Settings, Privacy & Security, Microphone."
        }
    }
}

@MainActor
@Observable
final class DictationCoordinator {
    typealias Sleep = @Sendable (Duration) async -> Void

    struct Delays: Sendable {
        static let completedReset: Duration = .milliseconds(1500)
        static let cancelledReset: Duration = .milliseconds(1500)
        static let failedReset: Duration = .seconds(4)
        static let maximumRecording: Duration = .seconds(600)

        var completedReset = Delays.completedReset
        var cancelledReset = Delays.cancelledReset
        var failedReset = Delays.failedReset
        var maximumRecording = Delays.maximumRecording
    }

    private(set) var state: RecordingState = .idle {
        didSet {
            transitionCount += 1
            onStateChange?(state)
        }
    }

    private(set) var lastTranscription: String?

    @ObservationIgnored var onStateChange: ((RecordingState) -> Void)?

    @ObservationIgnored private let recorder: any AudioRecording
    @ObservationIgnored private let engineProvider: any TranscriptionEngineProviding
    @ObservationIgnored private let inserter: any TextInserting
    @ObservationIgnored private let frontmostApplication: any FrontmostApplicationProviding
    @ObservationIgnored private let microphone: any MicrophoneAuthorizationProviding
    @ObservationIgnored private let delays: Delays
    @ObservationIgnored private let sleep: Sleep

    @ObservationIgnored private var transitionCount = 0
    @ObservationIgnored private var sessionID = 0
    @ObservationIgnored private var startProcessIdentifier: pid_t?
    @ObservationIgnored private var sessionLanguage: String?
    @ObservationIgnored private var transcriptionTask: Task<Void, Never>?
    @ObservationIgnored private var safetyCapTask: Task<Void, Never>?
    @ObservationIgnored private var resetTask: Task<Void, Never>?

    init(
        recorder: any AudioRecording,
        engineProvider: any TranscriptionEngineProviding,
        inserter: any TextInserting,
        frontmostApplication: any FrontmostApplicationProviding,
        microphone: any MicrophoneAuthorizationProviding,
        delays: Delays = Delays(),
        sleep: @escaping Sleep = { try? await Task.sleep(for: $0) }
    ) {
        self.recorder = recorder
        self.engineProvider = engineProvider
        self.inserter = inserter
        self.frontmostApplication = frontmostApplication
        self.microphone = microphone
        self.delays = delays
        self.sleep = sleep
        recorder.setInterruptionHandler(Self.makeInterruptionHandler(for: self))
    }

    // Built in a nonisolated static context so the handler, called on an arbitrary thread, is not main-actor isolated.
    private nonisolated static func makeInterruptionHandler(for coordinator: DictationCoordinator) -> @Sendable () -> Void {
        { [weak coordinator] in
            guard let coordinator else { return }
            Task { @MainActor in coordinator.recorderWasInterrupted() }
        }
    }

    private func recorderWasInterrupted() {
        guard state == .recording else { return }
        fail(with: DictationError.microphoneChanged)
    }

    var isInFlight: Bool {
        state == .recording || state == .processing
    }

    func handle(_ command: DictationCommand) {
        switch command {
        case .start(let language): startRecording(language: language)
        case .changeLanguage(let language) where state == .recording: sessionLanguage = language
        case .changeLanguage: break
        case .finish: finishRecording()
        // An aborted hold only discards its own recording; a transcription already in flight survives it.
        case .cancel where state == .recording: cancel()
        case .cancel: break
        case .escape: cancel()
        }
    }

    func copyLastTranscription() {
        guard let lastTranscription else { return }
        // No surface to report a failure on while idle.
        try? inserter.copyToClipboard(lastTranscription)
    }

    private func startRecording(language: String?) {
        guard apply(.startRecording) else { return }
        sessionID += 1
        sessionLanguage = language

        guard microphone.isMicrophoneAuthorized else {
            microphone.requestMicrophoneAccessIfNeeded()
            fail(with: DictationError.microphoneNotAuthorized)
            return
        }
        do {
            try engineProvider.validateConfiguration()
        } catch {
            fail(with: error)
            return
        }

        startProcessIdentifier = frontmostApplication.frontmostProcessIdentifier
        do {
            try recorder.start()
        } catch {
            fail(with: error)
            return
        }
        scheduleSafetyCap(for: sessionID)
    }

    private func finishRecording() {
        guard apply(.stopRecording) else { return }
        stopSafetyCap()

        let request: TranscriptionRequest
        let engine: any TranscriptionEngine
        do {
            let audio = try recorder.stop()
            request = TranscriptionRequest(audio: audio)
            engine = try engineProvider.makeEngine(language: sessionLanguage)
        } catch {
            fail(with: error)
            return
        }

        let session = sessionID
        transcriptionTask = Task { [weak self] in
            let result: Result<TranscriptionResult, any Error>
            do {
                result = .success(try await engine.transcribe(request))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            self?.transcriptionFinished(result, session: session)
        }
    }

    private func transcriptionFinished(_ result: Result<TranscriptionResult, any Error>, session: Int) {
        guard session == sessionID, state == .processing else { return }
        transcriptionTask = nil

        switch result {
        case .failure(is CancellationError):
            cancel()
        case .failure(let error):
            fail(with: error)
        case .success(let transcription):
            guard apply(.transcriptionSucceeded) else { return }
            lastTranscription = transcription.text
            let current = frontmostApplication.frontmostProcessIdentifier
            let pasteAllowed = current != nil && current == startProcessIdentifier
            do {
                let outcome = try inserter.insert(transcription.text, pasteAllowed: pasteAllowed)
                if apply(.insertionFinished(outcome)) {
                    scheduleReset(after: delays.completedReset)
                }
            } catch {
                fail(with: error)
            }
        }
    }

    private func cancel() {
        let previous = state
        guard apply(.cancel) else { return }
        switch previous {
        case .recording:
            stopSafetyCap()
            recorder.cancel()
        case .processing:
            transcriptionTask?.cancel()
            transcriptionTask = nil
        default:
            break
        }
        scheduleReset(after: delays.cancelledReset)
    }

    private func fail(with error: any Error) {
        let previous = state
        guard apply(.fail(message: error.localizedDescription)) else { return }
        if previous == .recording {
            stopSafetyCap()
            recorder.cancel()
        }
        transcriptionTask?.cancel()
        transcriptionTask = nil
        scheduleReset(after: delays.failedReset)
    }

    @discardableResult
    private func apply(_ event: RecordingState.Event) -> Bool {
        guard let next = state.next(on: event) else { return false }
        resetTask?.cancel()
        resetTask = nil
        state = next
        return true
    }

    private func scheduleSafetyCap(for session: Int) {
        let sleep = sleep
        let duration = delays.maximumRecording
        safetyCapTask = Task { [weak self] in
            await sleep(duration)
            guard !Task.isCancelled, let self, self.sessionID == session else { return }
            self.finishRecording()
        }
    }

    private func stopSafetyCap() {
        safetyCapTask?.cancel()
        safetyCapTask = nil
    }

    private func scheduleReset(after duration: Duration) {
        let sleep = sleep
        let expected = transitionCount
        resetTask = Task { [weak self] in
            await sleep(duration)
            // A state change since scheduling (for example a new press) owns the state now.
            guard !Task.isCancelled, let self, self.transitionCount == expected else { return }
            self.apply(.reset)
        }
    }
}
