import SwiftUI

struct LanguagesSection: View {
    static let title = "Languages"
    static let downloadMenuTitle = "Download Language..."
    static let cancelTitle = "Cancel"
    static let sourceCaption = "Languages are downloaded by macOS from Apple and stay on this Mac."
    static let installedLanguagesCaption = "Shortcuts can use the languages installed on this Mac."

    let languages: LanguageCatalog
    let inUse: Set<String>

    var body: some View {
        Section(Self.title) {
            switch languages.downloadState {
            case .downloading(let identifier, let fraction):
                HStack {
                    Text(LanguageOption.label(for: identifier))
                    progressView(fraction)
                    Button(Self.cancelTitle) {
                        languages.cancelDownload()
                    }
                }
            case .idle:
                downloadMenu
            case .failed(_, let message):
                downloadMenu
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Text(Self.sourceCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(Self.installedLanguagesCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var downloadMenu: some View {
        Menu(Self.downloadMenuTitle) {
            ForEach(languages.downloadable, id: \.self) { option in
                Button(option.label) {
                    languages.download(option.identifier, inUse: inUse)
                }
            }
        }
        .fixedSize()
        .disabled(languages.downloadable.isEmpty)
    }

    @ViewBuilder
    private func progressView(_ fraction: Double?) -> some View {
        if let fraction {
            ProgressView(value: fraction)
        } else {
            ProgressView()
                .progressViewStyle(.linear)
        }
    }
}
