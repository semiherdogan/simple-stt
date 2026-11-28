import Foundation
import Speech

struct LiveLanguageAssetProvider: LanguageAssetProviding {
    func supportedIdentifiers() async -> [String] {
        await DictationTranscriber.supportedLocales.map(\.identifier)
    }

    func installedIdentifiers() async -> [String] {
        await AppleDictationEngine.installedLocales().map(\.identifier)
    }

    func systemEquivalentIdentifier() async -> String? {
        await AppleDictationEngine.systemEquivalentLocale()?.identifier
    }

    func reservedIdentifiers() async -> [String] {
        await AssetInventory.reservedLocales.map(\.identifier)
    }

    func maximumReservedCount() -> Int {
        AssetInventory.maximumReservedLocales
    }

    func release(_ identifier: String) async -> Bool {
        await AssetInventory.release(reservedLocale: Locale(identifier: identifier))
    }

    func download(identifier: String, onProgress: @escaping @Sendable (Double?) -> Void) async throws {
        let transcriber = DictationTranscriber(locale: Locale(identifier: identifier), preset: AppleDictationEngine.preset)
        // nil means the language is already installed.
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) else { return }
        let progress = request.progress
        let observation = progress.observe(\.fractionCompleted, options: [.initial, .new]) { progress, _ in
            onProgress(progress.isIndeterminate ? nil : progress.fractionCompleted)
        }
        defer { observation.invalidate() }
        do {
            try await withTaskCancellationHandler {
                try await request.downloadAndInstall()
            } onCancel: {
                progress.cancel()
            }
        } catch {
            // A cancelled request may surface as a framework error rather than CancellationError.
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }
}
