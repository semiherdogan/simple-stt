import SwiftUI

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
