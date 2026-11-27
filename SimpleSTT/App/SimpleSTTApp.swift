import SwiftUI

@main
struct SimpleSTTApp: App {
    private let environment: AppEnvironment

    init() {
        environment = AppEnvironment()
        environment.bootstrap()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(coordinator: environment.coordinator, permissions: environment.permissions)
        } label: {
            Image(systemName: environment.coordinator.state.symbolName)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(settings: environment.settings, keychain: environment.keychain)
        }
    }
}

private struct MenuContent: View {
    let coordinator: DictationCoordinator
    let permissions: Permissions
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text(coordinator.state.statusText)
        Divider()
        if !permissions.isAccessibilityTrusted {
            Button("Grant Accessibility Access...") {
                permissions.openAccessibilitySettings()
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
}
