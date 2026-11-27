import SwiftUI

struct SettingsView: View {
    static let formWidth: CGFloat = 460
    static let promptMinLines = 3
    static let promptMaxLines = 6

    @Bindable var settings: SettingsStore
    let keychain: KeychainStore
    let headerStore: CustomHeaderStore

    @State private var apiKey = ""
    // nil until the Keychain read succeeds, so a failed read never overwrites the stored key.
    @State private var storedAPIKey: String?
    @State private var keychainError: String?
    @State private var launchAtLogin = LaunchAtLoginModel()

    var body: some View {
        Form {
            Section {
                TextField("Endpoint", text: $settings.endpoint, prompt: Text("https://api.example.com/v1"))
                endpointStatus
                TextField("Model", text: $settings.model)
                TextField("Prompt", text: $settings.prompt, axis: .vertical)
                    .lineLimit(Self.promptMinLines...Self.promptMaxLines)
                Text("Sent with every request as a hint: names, terms and preferred spellings. Leave empty to send nothing. Support depends on the provider.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("API Key", text: $apiKey)
                    .onChange(of: apiKey, saveAPIKey)
                if let keychainError {
                    Text(keychainError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            CustomHeadersSection(store: headerStore)
            Section {
                Picker("Push-to-talk key", selection: $settings.pushToTalkKey) {
                    ForEach(PushToTalkKey.allCases, id: \.self) { key in
                        Text(key.displayName).tag(key)
                    }
                }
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
            }
        }
        .formStyle(.grouped)
        .frame(width: Self.formWidth)
        .onAppear {
            loadAPIKey()
            launchAtLogin.reload()
        }
    }

    @ViewBuilder
    private var endpointStatus: some View {
        switch settings.resolvedEndpoint {
        case .success(let url):
            Text(url.absoluteString)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .failure(let error):
            Text(error.localizedDescription)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func loadAPIKey() {
        do {
            let value = try keychain.read() ?? ""
            apiKey = value
            storedAPIKey = value
            keychainError = nil
        } catch {
            keychainError = error.localizedDescription
        }
    }

    private func saveAPIKey() {
        guard let storedAPIKey, storedAPIKey != apiKey else { return }
        do {
            try keychain.save(apiKey)
            self.storedAPIKey = apiKey
            keychainError = nil
        } catch {
            keychainError = error.localizedDescription
        }
    }
}
