import AppKit
import ApplicationServices
import AVFoundation
import Observation

@MainActor
@Observable
final class Permissions: MicrophoneAuthorizationProviding, OnboardingPermissionProviding {
    // kAXTrustedCheckOptionPrompt is a mutable global that Swift 6 rejects as not concurrency safe.
    static let accessibilityPromptOptionKey = "AXTrustedCheckOptionPrompt"
    static let trustCheckInterval: Duration = .seconds(1)
    static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    static let microphoneSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")

    private(set) var isAccessibilityTrusted = false
    @ObservationIgnored private var trustTask: Task<Void, Never>?

    var isMicrophoneAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    var microphoneAuthorization: MicrophoneAuthorization {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    var isAccessibilityTrustedNow: Bool {
        AXIsProcessTrusted()
    }

    func requestMicrophoneAccessIfNeeded() {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else { return }
        // The completion handler overload would inherit main actor isolation and trap when AVFoundation calls it off main.
        Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
    }

    func requestMicrophoneAccess() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
    }

    // The prompt also registers the app in the Accessibility list.
    func promptAccessibility() {
        _ = promptForAccessibilityTrust()
    }

    private func promptForAccessibilityTrust() -> Bool {
        let options = [Self.accessibilityPromptOptionKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func whenAccessibilityTrusted(prompting: Bool = true, _ onTrusted: @escaping @MainActor () -> Void) {
        isAccessibilityTrusted = AXIsProcessTrusted()
        guard !isAccessibilityTrusted else {
            onTrusted()
            return
        }
        if prompting {
            isAccessibilityTrusted = promptForAccessibilityTrust()
            guard !isAccessibilityTrusted else {
                onTrusted()
                return
            }
        }

        trustTask?.cancel()
        trustTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.trustCheckInterval)
                guard AXIsProcessTrusted() else { continue }
                self?.isAccessibilityTrusted = true
                onTrusted()
                return
            }
        }
    }

    func openAccessibilitySettings() {
        guard let url = Self.accessibilitySettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    func openMicrophoneSettings() {
        guard let url = Self.microphoneSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}
