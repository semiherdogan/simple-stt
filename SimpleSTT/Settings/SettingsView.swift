import SwiftUI

struct SettingsView: View {
    static let formWidth: CGFloat = 460
    static let promptMinLines = 3
    static let promptMaxLines = 6
    static let remoteCaption = "Audio is sent to the endpoint above."
    static let onDeviceCaption = "Audio is transcribed on this Mac and is not sent anywhere."
    static let systemDefaultLanguageLabel = "System default"

    private struct LanguageOption: Hashable {
        let identifier: String
        let label: String
    }

    @Bindable var settings: SettingsStore
    let keychain: KeychainStore
    let headerStore: CustomHeaderStore

    @State private var apiKey = ""
    // nil until the Keychain read succeeds, so a failed read never overwrites the stored key.
    @State private var storedAPIKey: String?
    @State private var keychainError: String?
    @State private var launchAtLogin = LaunchAtLoginModel()
    @State private var languageOptions: [LanguageOption] = []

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
    private var openAICompatibleControls: some View {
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
        Text(Self.remoteCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var appleDictationControls: some View {
        Picker("Language", selection: $settings.dictationLanguage) {
            Text(Self.systemDefaultLanguageLabel).tag(AppleDictationEngine.systemLanguage)
            ForEach(displayedLanguageOptions, id: \.self) { option in
                Text(option.label).tag(option.identifier)
            }
        }
        .task { await loadLanguageOptions() }
        Text(Self.onDeviceCaption)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // A stored identifier missing from the list stays visible instead of the picker silently showing nothing.
    private var displayedLanguageOptions: [LanguageOption] {
        let stored = settings.dictationLanguage
        guard stored != AppleDictationEngine.systemLanguage,
              !languageOptions.contains(where: { $0.identifier == stored })
        else { return languageOptions }
        return languageOptions + [LanguageOption(identifier: stored, label: stored)]
    }

    private func loadLanguageOptions() async {
        guard languageOptions.isEmpty else { return }
        let locales = await AppleDictationEngine.supportedLocales()
        languageOptions = locales
            .map { locale in
                LanguageOption(
                    identifier: locale.identifier,
                    label: Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
                )
            }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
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
