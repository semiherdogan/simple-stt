import SwiftUI

struct SettingsView: View {
    static let formWidth: CGFloat = 460
    static let remoteCaption = "Audio is sent to the endpoint above."
    static let onDeviceCaption = "Audio is transcribed on this Mac and is not sent anywhere."

    @Bindable var settings: SettingsStore
    let keychain: KeychainStore
    let headerStore: CustomHeaderStore
    let captureState: ShortcutCaptureState
    let languages: LanguageCatalog
    let showSetupGuide: () -> Void

    @State private var apiKey = ""
    // nil until the Keychain read succeeds, so a failed read never overwrites the stored key.
    @State private var storedAPIKey: String?
    @State private var keychainError: String?
    @State private var launchAtLogin = LaunchAtLoginModel()

    var body: some View {
        Form {
            Section {
                Picker("Engine", selection: $settings.engineKind) {
                    ForEach(TranscriptionEngineKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                switch settings.engineKind {
                case .openAICompatible:
                    openAICompatibleControls
                case .appleDictation:
                    appleDictationControls
                }
            }
            if settings.engineKind == .openAICompatible {
                CustomHeadersSection(store: headerStore)
            }
            ShortcutsSection(settings: settings, captureState: captureState, languages: languages)
            if settings.engineKind == .appleDictation {
                LanguagesSection(
                    languages: languages,
                    inUse: Set(settings.shortcuts.map(\.language)).subtracting([ShortcutBinding.unsetLanguage])
                )
            }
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
        .frame(width: Self.formWidth)
        .onAppear {
            loadAPIKey()
            launchAtLogin.reload()
        }
        .task(id: settings.engineKind) {
            guard settings.engineKind == .appleDictation else { return }
            await languages.reload()
            settings.fillUnsetLanguages(with: languages.suggested)
        }
        .onChange(of: languages.installed) {
            settings.fillUnsetLanguages(with: languages.suggested)
        }
    }

    @ViewBuilder
    private var openAICompatibleControls: some View {
        TextField("Endpoint", text: $settings.endpoint, prompt: Text("https://api.example.com/v1"))
        endpointStatus
        TextField("Model", text: $settings.model)
        SecureField("API Key", text: $apiKey)
            .onChange(of: apiKey, saveAPIKey)
        if let keychainError {
            Text(keychainError)
                .font(.caption)
                .foregroundStyle(.red)
        }
        Text(Self.remoteCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var appleDictationControls: some View {
        Text(Self.onDeviceCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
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
