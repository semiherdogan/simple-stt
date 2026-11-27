import AppKit
import Foundation

@MainActor
final class AppEnvironment {
    static let testConfigurationEnvironmentKey = "XCTestConfigurationFilePath"

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment[testConfigurationEnvironmentKey] != nil
    }

    let settings: SettingsStore
    let keychain: KeychainStore
    let headerStore: CustomHeaderStore
    let permissions: Permissions
    let coordinator: DictationCoordinator
    private let hotkeyMonitor: HotkeyMonitor
    private let overlay: OverlayController?

    init() {
        let settings = SettingsStore()
        let keychain = KeychainStore()
        let headerStore = CustomHeaderStore(storage: KeychainStore(account: KeychainStore.customHeadersAccount))
        let permissions = Permissions()
        let levelMeter = AudioLevelMeter()
        let coordinator = DictationCoordinator(
            recorder: AudioRecorder(levelMeter: levelMeter),
            engineProvider: LiveTranscriptionEngineProvider(settings: settings, keychain: keychain, headerStore: headerStore),
            inserter: TextInserter(),
            frontmostApplication: WorkspaceFrontmostApplication(),
            microphone: permissions
        )
        let hotkeyMonitor = HotkeyMonitor(
            trigger: { settings.pushToTalkKey },
            onAction: { [weak coordinator] action in coordinator?.handle(action) }
        )
        let overlay = Self.isRunningTests
            ? nil
            : OverlayController(levelMeter: levelMeter, position: { settings.overlayPosition })
        coordinator.onStateChange = { [weak coordinator, weak hotkeyMonitor] state in
            guard let coordinator else { return }
            hotkeyMonitor?.setKeyDownObservation(coordinator.isInFlight)
            overlay?.update(state)
        }

        self.settings = settings
        self.keychain = keychain
        self.headerStore = headerStore
        self.permissions = permissions
        self.coordinator = coordinator
        self.hotkeyMonitor = hotkeyMonitor
        self.overlay = overlay
    }

    func bootstrap() {
        guard !Self.isRunningTests else { return }
        permissions.requestMicrophoneIfNeeded()
        permissions.whenAccessibilityTrusted { [weak self] in
            self?.hotkeyMonitor.start()
        }
    }
}

@MainActor
final class LiveTranscriptionEngineProvider: TranscriptionEngineProviding {
    private let settings: SettingsStore
    private let keychain: any SecretStorage
    private let headerStore: CustomHeaderStore
    private let session = OpenAICompatibleEngine.makeDefaultSession()

    init(settings: SettingsStore, keychain: any SecretStorage, headerStore: CustomHeaderStore) {
        self.settings = settings
        self.keychain = keychain
        self.headerStore = headerStore
    }

    func validateConfiguration() throws {
        switch settings.engineKind {
        case .openAICompatible:
            _ = try settings.validatedEndpointAndModel()
        case .appleDictation:
            return
        }
    }

    func makeEngine() throws -> any TranscriptionEngine {
        switch settings.engineKind {
        case .openAICompatible:
            return try makeOpenAICompatibleEngine()
        case .appleDictation:
            return AppleDictationEngine(languageIdentifier: settings.dictationLanguage)
        }
    }

    private func makeOpenAICompatibleEngine() throws -> OpenAICompatibleEngine {
        let (endpoint, model) = try settings.validatedEndpointAndModel()
        let headers: [HTTPHeaderField]
        do {
            headers = try CustomHeaderValidator.validate(headerStore.load())
        } catch is CustomHeaderValidationError {
            throw ConfigurationError.invalidHeaders
        }
        let configuration = OpenAICompatibleEngine.Configuration(
            endpoint: endpoint,
            model: model,
            apiKey: try keychain.read(),
            headers: headers,
            prompt: settings.requestPrompt
        )
        return OpenAICompatibleEngine(configuration: configuration, session: session)
    }
}

@MainActor
final class WorkspaceFrontmostApplication: FrontmostApplicationProviding {
    var frontmostProcessIdentifier: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }
}
