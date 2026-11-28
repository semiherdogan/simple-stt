import SwiftUI

@main
struct SimpleSTTApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private var environment: AppEnvironment { appDelegate.environment }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(
                coordinator: environment.coordinator,
                onboardingModel: environment.onboardingModel,
                showSetupGuide: { [environment] in environment.presentOnboarding() }
            )
        } label: {
            Image(systemName: environment.coordinator.state.symbolName)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(
                settings: environment.settings,
                keychain: environment.keychain,
                headerStore: environment.headerStore,
                captureState: environment.captureState,
                languages: environment.languages,
                showSetupGuide: { [environment] in environment.presentOnboarding() }
            )
        }
    }
}

private struct MenuContent: View {
    let coordinator: DictationCoordinator
    let onboardingModel: OnboardingModel
    let showSetupGuide: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(coordinator.state.statusText)
        Divider()
        Button("Copy Last Transcription") {
            coordinator.copyLastTranscription()
        }
        .disabled(coordinator.lastTranscription == nil)
        if onboardingModel.isPermissionMissing {
            Button(OnboardingText.menuItem) {
                showSetupGuide()
            }
        }
        Button("Settings...") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit SimpleSTT") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

enum MenuBarSymbol {
    static let idle = "waveform"
    static let recording = "mic.fill"
    static let processing = "ellipsis"
    static let completed = "checkmark"
    static let cancelled = "xmark"
    static let failed = "exclamationmark.triangle"
}

extension RecordingState {
    var symbolName: String {
        switch self {
        case .idle: MenuBarSymbol.idle
        case .recording: MenuBarSymbol.recording
        case .processing, .inserting: MenuBarSymbol.processing
        case .completed: MenuBarSymbol.completed
        case .cancelled: MenuBarSymbol.cancelled
        case .failed: MenuBarSymbol.failed
        }
    }

    var statusText: String {
        switch self {
        case .idle: "Ready"
        case .recording: "Recording"
        case .processing, .inserting: "Transcribing"
        case .completed(.inserted): "Inserted"
        case .completed(.copiedToClipboard): "Copied to clipboard"
        case .cancelled: "Cancelled"
        case .failed(let message): message
        }
    }

    var overlayText: String? {
        switch self {
        case .idle, .recording, .failed: nil
        case .processing, .inserting: statusText
        case .completed(.inserted): "Done"
        case .completed(.copiedToClipboard): "Copied"
        case .cancelled: statusText
        }
    }
}
