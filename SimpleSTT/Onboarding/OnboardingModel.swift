import Foundation
import Observation

enum MicrophoneAuthorization: Equatable {
    case notDetermined
    case granted
    case denied
}

@MainActor
protocol OnboardingPermissionProviding: AnyObject {
    var microphoneAuthorization: MicrophoneAuthorization { get }
    var isAccessibilityTrustedNow: Bool { get }
    func requestMicrophoneAccess() async
    func promptAccessibility()
    func openMicrophoneSettings()
    func openAccessibilitySettings()
}

@MainActor
@Observable
final class OnboardingModel {
    enum LaunchAction: Equatable {
        case none
        case completeSilently
        case present
    }

    enum MicrophoneAction: Equatable {
        case request
        case openSettings
    }

    static let refreshInterval: Duration = .seconds(1)

    @ObservationIgnored private let permissions: any OnboardingPermissionProviding
    @ObservationIgnored private let settings: SettingsStore

    private(set) var microphone: MicrophoneAuthorization
    private(set) var isAccessibilityTrusted: Bool

    init(permissions: any OnboardingPermissionProviding, settings: SettingsStore) {
        self.permissions = permissions
        self.settings = settings
        microphone = permissions.microphoneAuthorization
        isAccessibilityTrusted = permissions.isAccessibilityTrustedNow
    }

    static func launchAction(
        hasCompletedOnboarding: Bool,
        microphone: MicrophoneAuthorization,
        isAccessibilityTrusted: Bool
    ) -> LaunchAction {
        guard !hasCompletedOnboarding else { return .none }
        return microphone == .granted && isAccessibilityTrusted ? .completeSilently : .present
    }

    // Returns whether the window should be shown; existing installs with both permissions complete silently.
    func resolveLaunch() -> Bool {
        refresh()
        switch Self.launchAction(
            hasCompletedOnboarding: settings.hasCompletedOnboarding,
            microphone: microphone,
            isAccessibilityTrusted: isAccessibilityTrusted
        ) {
        case .none:
            return false
        case .completeSilently:
            settings.hasCompletedOnboarding = true
            return false
        case .present:
            return true
        }
    }

    var microphoneAction: MicrophoneAction? {
        switch microphone {
        case .notDetermined: .request
        case .denied: .openSettings
        case .granted: nil
        }
    }

    var isPermissionMissing: Bool {
        microphone != .granted || !isAccessibilityTrusted
    }

    var shortcutDisplayName: String? {
        settings.shortcuts.first { !$0.keys.isEmpty }?.displayName
    }

    var engineKind: TranscriptionEngineKind {
        settings.engineKind
    }

    func refresh() {
        let currentMicrophone = permissions.microphoneAuthorization
        if currentMicrophone != microphone { microphone = currentMicrophone }
        let currentTrust = permissions.isAccessibilityTrustedNow
        if currentTrust != isAccessibilityTrusted { isAccessibilityTrusted = currentTrust }
    }

    // Permissions are granted in System Settings, outside the app, so the window re-reads them while visible.
    func monitorPermissions() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: Self.refreshInterval)
        }
    }

    func performMicrophoneAction() async {
        switch microphoneAction {
        case .request:
            await permissions.requestMicrophoneAccess()
            refresh()
        case .openSettings:
            permissions.openMicrophoneSettings()
        case nil:
            return
        }
    }

    func performAccessibilityAction() {
        permissions.promptAccessibility()
        permissions.openAccessibilitySettings()
    }

    func complete() {
        settings.hasCompletedOnboarding = true
    }
}
