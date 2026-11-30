import SwiftUI

enum GeneralSettingsText {
    static let lowersOutputTitle = "Lower other audio while recording"
    static let lowersOutputCaption = "Turns the system volume down to \(Int((OutputVolumeDucker.duckingFactor * 100).rounded())) percent of its level while you dictate, and back up when you release the shortcut."
}

struct GeneralSettingsTab: View {
    @Bindable var settings: SettingsStore
    let showSetupGuide: () -> Void

    @State private var launchAtLogin = LaunchAtLoginModel()

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isRegistered },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if let approvalHint = launchAtLogin.approvalHint {
                    Text(approvalHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let launchError = launchAtLogin.errorMessage {
                    Text(launchError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Toggle(GeneralSettingsText.lowersOutputTitle, isOn: $settings.lowersOutputWhileRecording)
                Text(GeneralSettingsText.lowersOutputCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Overlay position", selection: $settings.overlayPosition) {
                    ForEach(OverlayPosition.allCases, id: \.self) { position in
                        Text(position.displayName).tag(position)
                    }
                }
                Button(OnboardingText.settingsButtonTitle) {
                    showSetupGuide()
                }
                Text(OnboardingText.settingsButtonCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: SettingsView.formWidth)
        .onAppear {
            launchAtLogin.reload()
        }
    }
}
