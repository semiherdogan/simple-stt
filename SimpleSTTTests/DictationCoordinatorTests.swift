import Foundation
import Testing
@testable import SimpleSTT

private final class FakeRecorder: AudioRecording {
    static let audio = RecordedAudio(pcm: Data([1, 2, 3, 4]), sampleRate: AudioRecorder.targetSampleRate)

    var startCount = 0
    var stopCount = 0
    var cancelCount = 0
    private(set) var interruptionHandler: (@Sendable () -> Void)?

    func setInterruptionHandler(_ handler: (@Sendable () -> Void)?) {
        interruptionHandler = handler
    }

    func start() throws {
        startCount += 1
    }

    func stop() throws -> RecordedAudio {
        stopCount += 1
        return Self.audio
    }

    func cancel() {
        cancelCount += 1
    }
}

private actor FakeEngine: TranscriptionEngine {
    enum Behavior {
        case succeed(String)
        case fail(TranscriptionError)
        // Ignores cancellation and returns only when released, to model a late response.
        case gated(String)
    }

    private let behavior: Behavior
    private(set) var requests: [TranscriptionRequest] = []
    private var gate: CheckedContinuation<Void, Never>?
    private var released = false

    init(_ behavior: Behavior) {
        self.behavior = behavior
    }

    var callCount: Int { requests.count }

    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionResult {
        requests.append(request)
        switch behavior {
        case .succeed(let text):
            return TranscriptionResult(text: text, duration: 0)
        case .fail(let error):
            throw error
        case .gated(let text):
            if !released {
                await withCheckedContinuation { gate = $0 }
            }
            return TranscriptionResult(text: text, duration: 0)
        }
    }

    func release() {
        released = true
        gate?.resume()
        gate = nil
    }
}

@MainActor
private final class FakeEngineProvider: TranscriptionEngineProviding {
    var configurationError: (any Error)?
    var engine: FakeEngine
    private(set) var requestedLanguages: [String?] = []

    init(engine: FakeEngine, configurationError: (any Error)? = nil) {
        self.engine = engine
        self.configurationError = configurationError
    }

    func validateConfiguration() throws {
        if let configurationError { throw configurationError }
    }

    func makeEngine(language: String?) throws -> any TranscriptionEngine {
        requestedLanguages.append(language)
        try validateConfiguration()
        return engine
    }
}

@MainActor
private final class FakeInserter: TextInserting {
    var calls: [(text: String, pasteAllowed: Bool)] = []
    var copied: [String] = []

    func insert(_ text: String, pasteAllowed: Bool) throws -> RecordingOutcome {
        calls.append((text, pasteAllowed))
        return pasteAllowed ? .inserted : .copiedToClipboard
    }

    func copyToClipboard(_ text: String) throws {
        copied.append(text)
    }
}

@MainActor
private final class FakeFrontmostApplication: FrontmostApplicationProviding {
    var frontmostProcessIdentifier: pid_t?

    init(_ pid: pid_t?) {
        frontmostProcessIdentifier = pid
    }
}

@MainActor
private final class FakeMicrophone: MicrophoneAuthorizationProviding {
    var isMicrophoneAuthorized: Bool
    var requestAccessCount = 0

    init(authorized: Bool) {
        isMicrophoneAuthorized = authorized
    }

    func requestMicrophoneAccessIfNeeded() {
        requestAccessCount += 1
    }
}

@MainActor
private final class ManualSleeper {
    private var waiters: [(duration: Duration, continuation: CheckedContinuation<Void, Never>)] = []

    func sleep(for duration: Duration) async {
        await withCheckedContinuation { waiters.append((duration, $0)) }
    }

    func pendingCount(for duration: Duration) -> Int {
        waiters.filter { $0.duration == duration }.count
    }

    func fire(_ duration: Duration) {
        let matching = waiters.filter { $0.duration == duration }
        waiters.removeAll { $0.duration == duration }
        matching.forEach { $0.continuation.resume() }
    }
}

@MainActor
struct DictationCoordinatorTests {
    private static let transcript = "hello world"
    private static let startApp: pid_t = 100
    private static let otherApp: pid_t = 200
    private static let maxYields = 1_000
    private static let waitTimeout: Duration = .seconds(5)
    private static let start = DictationCommand.start(language: nil)
    private static let firstLanguage = "tr_TR"
    private static let secondLanguage = "en_US"

    private let recorder = FakeRecorder()
    private let inserter = FakeInserter()
    private let frontmost = FakeFrontmostApplication(startApp)
    private let microphone = FakeMicrophone(authorized: true)
    private let sleeper = ManualSleeper()

    private func makeCoordinator(
        engine: FakeEngine = FakeEngine(.succeed(transcript)),
        configurationError: (any Error)? = nil
    ) -> (DictationCoordinator, FakeEngineProvider) {
        let provider = FakeEngineProvider(engine: engine, configurationError: configurationError)
        let sleeper = sleeper
        let coordinator = DictationCoordinator(
            recorder: recorder,
            engineProvider: provider,
            inserter: inserter,
            frontmostApplication: frontmost,
            microphone: microphone,
            sleep: { duration in await sleeper.sleep(for: duration) }
        )
        return (coordinator, provider)
    }

    private func waitUntil(_ condition: () async -> Bool) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.waitTimeout)
        while clock.now < deadline {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("Condition not met in time")
    }

    @Test func happyPathPastesIntoSameApp() async {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(Self.start)
        #expect(coordinator.state == .recording)
        #expect(recorder.startCount == 1)

        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        #expect(recorder.stopCount == 1)
        #expect(inserter.calls.count == 1)
        #expect(inserter.calls.first?.text == Self.transcript)
        #expect(inserter.calls.first?.pasteAllowed == true)
        let request = await provider.engine.requests.first
        #expect(request?.audio == FakeRecorder.audio)
    }

    @Test func startLanguageIsPassedToProvider() {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(.start(language: Self.firstLanguage))
        coordinator.handle(.finish)

        #expect(provider.requestedLanguages == [Self.firstLanguage])
    }

    @Test func startWithoutLanguagePassesNil() {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)

        #expect(provider.requestedLanguages == [nil])
    }

    @Test func changeLanguageWhileRecordingChangesPassedLanguage() {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(.start(language: Self.firstLanguage))
        coordinator.handle(.changeLanguage(Self.secondLanguage))
        coordinator.handle(.finish)

        #expect(provider.requestedLanguages == [Self.secondLanguage])
    }

    @Test func changeLanguageToDefaultWhileRecordingPassesNil() {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(.start(language: Self.firstLanguage))
        coordinator.handle(.changeLanguage(nil))
        coordinator.handle(.finish)

        #expect(provider.requestedLanguages == [nil])
    }

    @Test func changeLanguageOutsideRecordingIsIgnored() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, provider) = makeCoordinator(engine: engine)

        coordinator.handle(.changeLanguage(Self.secondLanguage))
        #expect(coordinator.state == .idle)

        coordinator.handle(.start(language: Self.firstLanguage))
        coordinator.handle(.finish)
        coordinator.handle(.changeLanguage(Self.secondLanguage))
        #expect(coordinator.state == .processing)
        #expect(provider.requestedLanguages == [Self.firstLanguage])

        await engine.release()
        await waitUntil { coordinator.state == .completed(.inserted) }
        coordinator.handle(.changeLanguage(Self.secondLanguage))
        coordinator.handle(.start(language: nil))
        coordinator.handle(.finish)

        #expect(provider.requestedLanguages == [Self.firstLanguage, nil])
    }

    @Test func lastTranscriptionIsSetForInsertedOutcome() async {
        let (coordinator, _) = makeCoordinator()
        #expect(coordinator.lastTranscription == nil)
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        #expect(coordinator.lastTranscription == Self.transcript)
    }

    @Test func lastTranscriptionIsSetForCopiedOutcome() async {
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        frontmost.frontmostProcessIdentifier = Self.otherApp
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.copiedToClipboard) }

        #expect(coordinator.lastTranscription == Self.transcript)
    }

    @Test func lastTranscriptionSurvivesLaterFailure() async {
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        provider.configurationError = ConfigurationError.invalidEndpoint
        coordinator.handle(Self.start)

        #expect(coordinator.state == .failed(message: ConfigurationError.invalidEndpoint.localizedDescription))
        #expect(coordinator.lastTranscription == Self.transcript)
    }

    @Test func lastTranscriptionIsReplacedBySecondSuccess() async {
        let secondTranscript = "second text"
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        provider.engine = FakeEngine(.succeed(secondTranscript))
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state != .processing }

        #expect(coordinator.state == .completed(.inserted))
        #expect(coordinator.lastTranscription == secondTranscript)
    }

    @Test func lastTranscriptionSurvivesLaterEngineFailure() async {
        let error = TranscriptionError.rateLimited
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        provider.engine = FakeEngine(.fail(error))
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state != .processing }

        #expect(coordinator.state == .failed(message: error.localizedDescription))
        #expect(coordinator.lastTranscription == Self.transcript)
    }

    @Test func lastTranscriptionSurvivesLaterCancel() async {
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        coordinator.handle(Self.start)
        coordinator.handle(.cancel)

        #expect(coordinator.state == .cancelled)
        #expect(coordinator.lastTranscription == Self.transcript)
    }

    @Test func copyLastTranscriptionPassesStoredTextToInserter() async {
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }

        coordinator.copyLastTranscription()

        #expect(inserter.copied == [Self.transcript])
        #expect(coordinator.state == .completed(.inserted))
    }

    @Test func copyLastTranscriptionWithoutValueDoesNothing() {
        let (coordinator, _) = makeCoordinator()
        coordinator.copyLastTranscription()

        #expect(inserter.copied.isEmpty)
        #expect(coordinator.state == .idle)
    }

    @Test func frontmostAppChangeCopiesOnly() async {
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        frontmost.frontmostProcessIdentifier = Self.otherApp
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.copiedToClipboard) }

        #expect(inserter.calls.first?.pasteAllowed == false)
    }

    @Test func cancelWhileRecordingNeverCallsEngine() async {
        let engine = FakeEngine(.succeed(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)
        coordinator.handle(.cancel)

        #expect(coordinator.state == .cancelled)
        #expect(recorder.cancelCount == 1)
        #expect(recorder.stopCount == 0)
        #expect(await engine.callCount == 0)
    }

    @Test func cancelWhileProcessingKeepsTranscription() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { await engine.callCount == 1 }

        coordinator.handle(.cancel)
        #expect(coordinator.state == .processing)

        await engine.release()
        await waitUntil { coordinator.state == .completed(.inserted) }
        #expect(inserter.calls.count == 1)
        #expect(inserter.calls.first?.text == Self.transcript)
    }

    @Test func escapeWhileProcessingDiscardsLateResult() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { await engine.callCount == 1 }

        coordinator.handle(.escape)
        #expect(coordinator.state == .cancelled)

        await engine.release()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(inserter.calls.isEmpty)
        #expect(coordinator.state == .cancelled)
    }

    @Test func escapeWhileHoldingDuringProcessingCancels() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        let bindings = [ShortcutBinding(keys: [.rightCommand])]
        var gesture = ShortcutGesture()
        let origin: TimeInterval = 0

        let inputs: [ShortcutGesture.Input] = [
            .modifiersChanged(pressed: [.rightCommand], at: origin),
            .activationElapsed(at: origin + ShortcutGesture.activationDelay),
            .modifiersChanged(pressed: [], at: origin + ShortcutGesture.minimumHold)
        ]
        for input in inputs {
            if let action = gesture.handle(input, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        }
        await waitUntil { await engine.callCount == 1 }
        #expect(coordinator.state == .processing)

        let secondPress = origin + 1
        let secondInputs: [ShortcutGesture.Input] = [
            .modifiersChanged(pressed: [.rightCommand], at: secondPress),
            .activationElapsed(at: secondPress + ShortcutGesture.activationDelay)
        ]
        for input in secondInputs {
            if let action = gesture.handle(input, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        }
        #expect(gesture.isHeld)
        #expect(coordinator.state == .processing)

        if let action = gesture.handle(.otherKeyPressed(isEscape: true), bindings: bindings) {
            coordinator.handle(DictationCommand(action))
        }
        #expect(coordinator.state == .cancelled)

        await engine.release()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(inserter.calls.isEmpty)
        #expect(coordinator.state == .cancelled)
    }

    @Test func escapeWhilePendingDuringProcessingCancels() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        let bindings = [ShortcutBinding(keys: [.rightCommand])]
        var gesture = ShortcutGesture()
        let origin: TimeInterval = 0

        let inputs: [ShortcutGesture.Input] = [
            .modifiersChanged(pressed: [.rightCommand], at: origin),
            .activationElapsed(at: origin + ShortcutGesture.activationDelay),
            .modifiersChanged(pressed: [], at: origin + ShortcutGesture.minimumHold)
        ]
        for input in inputs {
            if let action = gesture.handle(input, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        }
        await waitUntil { await engine.callCount == 1 }
        #expect(coordinator.state == .processing)

        let press = ShortcutGesture.Input.modifiersChanged(pressed: [.rightCommand], at: origin + 1)
        if let action = gesture.handle(press, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        #expect(gesture.isPending)
        #expect(coordinator.state == .processing)

        if let action = gesture.handle(.otherKeyPressed(isEscape: true), bindings: bindings) {
            coordinator.handle(DictationCommand(action))
        }
        #expect(coordinator.state == .cancelled)

        await engine.release()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(inserter.calls.isEmpty)
        #expect(coordinator.state == .cancelled)
    }

    @Test func escapeWhileSuppressedDuringProcessingCancels() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        let bindings = [ShortcutBinding(keys: [.rightCommand])]
        var gesture = ShortcutGesture()
        let origin: TimeInterval = 0

        let inputs: [ShortcutGesture.Input] = [
            .modifiersChanged(pressed: [.rightCommand], at: origin),
            .activationElapsed(at: origin + ShortcutGesture.activationDelay),
            .modifiersChanged(pressed: [], at: origin + ShortcutGesture.minimumHold)
        ]
        for input in inputs {
            if let action = gesture.handle(input, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        }
        await waitUntil { await engine.callCount == 1 }
        #expect(coordinator.state == .processing)

        let press = ShortcutGesture.Input.modifiersChanged(pressed: [.rightCommand], at: origin + 1)
        if let action = gesture.handle(press, bindings: bindings) { coordinator.handle(DictationCommand(action)) }
        #expect(gesture.isPending)

        let otherKey = ShortcutGesture.Input.otherKeyPressed(isEscape: false)
        let otherAction = gesture.handle(otherKey, bindings: bindings)
        #expect(otherAction == nil)
        #expect(!gesture.isPending)
        #expect(coordinator.state == .processing)

        if let action = gesture.handle(.otherKeyPressed(isEscape: true), bindings: bindings) {
            coordinator.handle(DictationCommand(action))
        }
        #expect(coordinator.state == .cancelled)

        await engine.release()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(inserter.calls.isEmpty)
        #expect(coordinator.state == .cancelled)
    }

    @Test func engineErrorFailsWithDescription() async {
        let error = TranscriptionError.rateLimited
        let (coordinator, _) = makeCoordinator(engine: FakeEngine(.fail(error)))
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state != .processing }

        #expect(coordinator.state == .failed(message: error.localizedDescription))
        #expect(inserter.calls.isEmpty)
    }

    @Test func invalidConfigurationFailsWithoutRecording() {
        let error = ConfigurationError.invalidEndpoint
        let (coordinator, _) = makeCoordinator(configurationError: error)
        coordinator.handle(Self.start)

        #expect(coordinator.state == .failed(message: error.localizedDescription))
        #expect(recorder.startCount == 0)
    }

    @Test func missingMicrophoneAuthorizationFailsWithoutRecording() {
        microphone.isMicrophoneAuthorized = false
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)

        #expect(coordinator.state == .failed(message: DictationError.microphoneNotAuthorized.localizedDescription))
        #expect(recorder.startCount == 0)
        #expect(microphone.requestAccessCount == 1)
    }

    @Test func authorizedStartDoesNotRequestMicrophoneAccess() {
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)

        #expect(coordinator.state == .recording)
        #expect(microphone.requestAccessCount == 0)
    }

    @Test func startWhileProcessingIsIgnored() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        coordinator.handle(Self.start)

        #expect(coordinator.state == .processing)
        #expect(recorder.startCount == 1)
        await engine.release()
        await waitUntil { coordinator.state == .completed(.inserted) }
    }

    @Test func newStartDuringCompletedSurvivesPendingReset() async {
        let resetDelay = DictationCoordinator.Delays.completedReset
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { coordinator.state == .completed(.inserted) }
        await waitUntil { sleeper.pendingCount(for: resetDelay) == 1 }

        coordinator.handle(Self.start)
        #expect(coordinator.state == .recording)

        sleeper.fire(resetDelay)
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(coordinator.state == .recording)
        #expect(recorder.startCount == 2)
    }

    @Test func completedResetsToIdleAfterDelay() async {
        let resetDelay = DictationCoordinator.Delays.completedReset
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { sleeper.pendingCount(for: resetDelay) == 1 }

        sleeper.fire(resetDelay)
        await waitUntil { coordinator.state == .idle }
    }

    @Test func interruptionWhileRecordingFailsAndCancelsRecorder() async {
        let engine = FakeEngine(.succeed(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)

        recorder.interruptionHandler?()
        await waitUntil { coordinator.state != .recording }

        #expect(coordinator.state == .failed(message: DictationError.microphoneChanged.localizedDescription))
        #expect(recorder.cancelCount == 1)
        #expect(recorder.stopCount == 0)
        #expect(await engine.callCount == 0)
    }

    @Test func interruptionWhileProcessingIsIgnored() async {
        let engine = FakeEngine(.gated(Self.transcript))
        let (coordinator, _) = makeCoordinator(engine: engine)
        coordinator.handle(Self.start)
        coordinator.handle(.finish)
        await waitUntil { await engine.callCount == 1 }

        recorder.interruptionHandler?()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(coordinator.state == .processing)
        #expect(recorder.cancelCount == 0)
        await engine.release()
        await waitUntil { coordinator.state == .completed(.inserted) }
    }

    @Test func interruptionWhileIdleIsIgnored() async {
        let (coordinator, _) = makeCoordinator()

        recorder.interruptionHandler?()
        for _ in 0..<Self.maxYields { await Task.yield() }

        #expect(coordinator.state == .idle)
        #expect(recorder.cancelCount == 0)
    }

    @Test func safetyCapFinishesRecording() async {
        let capDelay = DictationCoordinator.Delays.maximumRecording
        let (coordinator, _) = makeCoordinator()
        coordinator.handle(Self.start)
        await waitUntil { sleeper.pendingCount(for: capDelay) == 1 }

        sleeper.fire(capDelay)
        await waitUntil { coordinator.state == .completed(.inserted) }
        #expect(recorder.stopCount == 1)
    }

    @Test func safetyCapFinishUsesSessionLanguage() async {
        let capDelay = DictationCoordinator.Delays.maximumRecording
        let (coordinator, provider) = makeCoordinator()
        coordinator.handle(.start(language: Self.firstLanguage))
        coordinator.handle(.changeLanguage(Self.secondLanguage))
        await waitUntil { sleeper.pendingCount(for: capDelay) == 1 }

        sleeper.fire(capDelay)
        await waitUntil { coordinator.state == .completed(.inserted) }
        #expect(provider.requestedLanguages == [Self.secondLanguage])
    }

    @Test func gestureActionsMapToCommands() {
        let withLanguage = ShortcutBinding(keys: [.rightCommand], language: Self.firstLanguage)
        let withDefault = ShortcutBinding(keys: [.rightOption])

        #expect(DictationCommand(.start(withLanguage)) == .start(language: Self.firstLanguage))
        #expect(DictationCommand(.start(withDefault)) == .start(language: nil))
        #expect(DictationCommand(.switched(withLanguage)) == .changeLanguage(Self.firstLanguage))
        #expect(DictationCommand(.switched(withDefault)) == .changeLanguage(nil))
        #expect(DictationCommand(.finish) == .finish)
        #expect(DictationCommand(.cancel) == .cancel)
        #expect(DictationCommand(.escape) == .escape)
    }
}
