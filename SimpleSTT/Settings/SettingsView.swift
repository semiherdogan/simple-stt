import SwiftUI

struct SettingsView: View {
    static let formWidth: CGFloat = 460

    let settings: SettingsStore
    let keychain: KeychainStore
    let headerStore: CustomHeaderStore
    let captureState: ShortcutCaptureState
    let languages: LanguageCatalog
    let showSetupGuide: () -> Void

    @State private var selection = SettingsTab.general

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbolName) }
                    .tag(tab)
            }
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
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:
            GeneralSettingsTab(settings: settings, showSetupGuide: showSetupGuide)
        case .transcription:
            TranscriptionSettingsTab(
                settings: settings,
                keychain: keychain,
                headerStore: headerStore,
                languages: languages
            )
        case .shortcuts:
            Form {
                ShortcutsSection(settings: settings, captureState: captureState, languages: languages)
            }
            .formStyle(.grouped)
            .frame(width: Self.formWidth)
        case .about:
            AboutSettingsTab()
        }
    }
}
