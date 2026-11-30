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
    let captureState: ShortcutCaptureState
    // App lifetime, so a running download survives closing and reopening Settings.
    let languages = LanguageCatalog()
    let coordinator: DictationCoordinator
    private let hotkeyMonitor: HotkeyMonitor
    private let overlay: OverlayController?
    private let volumeDucker: OutputVolumeDucker?
    let onboardingModel: OnboardingModel
    private let onboarding: OnboardingController?
    private var menuObserver: (any NSObjectProtocol)?

    init() {
        let settings = SettingsStore()
        let keychain = KeychainStore()
        let headerStore = CustomHeaderStore(storage: KeychainStore(account: KeychainStore.customHeadersAccount))
        let permissions = Permissions()
        let captureState = ShortcutCaptureState()
        let levelMeter = AudioLevelMeter()
        let coordinator = DictationCoordinator(
            recorder: AudioRecorder(levelMeter: levelMeter),
            engineProvider: LiveTranscriptionEngineProvider(settings: settings, keychain: keychain, headerStore: headerStore),
            inserter: TextInserter(),
            frontmostApplication: WorkspaceFrontmostApplication(),
            microphone: permissions
        )
        let hotkeyMonitor = HotkeyMonitor(
            bindings: { settings.shortcuts },
            captureState: captureState,
            onAction: { [weak coordinator] action in coordinator?.handle(DictationCommand(action)) }
        )
        let overlay = Self.isRunningTests
            ? nil
            : OverlayController(levelMeter: levelMeter, position: { settings.overlayPosition })
        let volumeDucker = Self.isRunningTests
            ? nil
            : OutputVolumeDucker(
                volumeControl: CoreAudioOutputVolumeControl(),
                isEnabled: { settings.lowersOutputWhileRecording },
                store: UserDefaultsOutputVolumeDuckStore()
            )
        let onboardingModel = OnboardingModel(permissions: permissions, settings: settings)
        coordinator.onStateChange = { [weak coordinator, weak hotkeyMonitor, weak onboardingModel] state in
            guard let coordinator else { return }
            hotkeyMonitor?.setKeyDownObservation(coordinator.isInFlight)
            overlay?.update(state)
            if state == .recording {
                volumeDucker?.recordingStarted()
            } else {
                volumeDucker?.recordingEnded()
            }
            onboardingModel?.refresh()
        }

        self.settings = settings
        self.keychain = keychain
        self.headerStore = headerStore
        self.permissions = permissions
        self.captureState = captureState
        self.coordinator = coordinator
        self.hotkeyMonitor = hotkeyMonitor
        self.overlay = overlay
        self.volumeDucker = volumeDucker
        self.onboardingModel = onboardingModel
        self.onboarding = Self.isRunningTests ? nil : OnboardingController(model: onboardingModel)
    }

    func bootstrap() {
        guard !Self.isRunningTests else { return }
        volumeDucker?.restoreAfterUnexpectedExit()
        // The welcome window explains and triggers the permission requests, so launch does not prompt while it shows.
        let showsOnboarding = onboardingModel.resolveLaunch()
        if !showsOnboarding {
            permissions.requestMicrophoneAccessIfNeeded()
        }
        permissions.whenAccessibilityTrusted(prompting: !showsOnboarding) { [weak self] in
            self?.hotkeyMonitor.start()
            self?.onboardingModel.refresh()
        }
        if showsOnboarding {
            onboarding?.present()
        }
        if menuObserver == nil {
            menuObserver = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onboardingModel.refresh()
                }
            }
        }
        Task { [settings] in
            let suggestion = await LanguageOption.suggested()
            settings.fillUnsetLanguages(with: suggestion)
        }
    }

    func endOutputVolumeDuck() {
        volumeDucker?.recordingEnded()
    }

    func presentOnboarding() {
        onboarding?.present()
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

    func makeEngine(language: String?) throws -> any TranscriptionEngine {
        switch settings.engineKind {
        case .openAICompatible:
            return try makeOpenAICompatibleEngine()
        case .appleDictation:
            return AppleDictationEngine(languageIdentifier: language ?? ShortcutBinding.unsetLanguage)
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
            headers: headers
        )
        return OpenAICompatibleEngine(configuration: configuration, session: session)
    }
}

extension DictationCommand {
    init(_ action: ShortcutGesture.Action) {
        switch action {
        case .start(let binding): self = .start(language: Self.language(of: binding))
        case .switched(let binding): self = .changeLanguage(Self.language(of: binding))
        case .finish: self = .finish
        case .cancel: self = .cancel
        case .escape: self = .escape
        }
    }

    private static func language(of binding: ShortcutBinding) -> String? {
        binding.language == ShortcutBinding.unsetLanguage ? nil : binding.language
    }
}

@MainActor
final class WorkspaceFrontmostApplication: FrontmostApplicationProviding {
    var frontmostProcessIdentifier: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }
}
