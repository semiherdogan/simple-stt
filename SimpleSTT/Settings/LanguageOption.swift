import Foundation

struct LanguageOption: Hashable, Sendable {
    static let notInstalledSuffix = " (not installed)"

    let identifier: String
    let label: String

    static func label(for identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    // BCP 47 form so "en-US" and "en_US" compare equal, as in AppleDictationEngine.isInstalled.
    static func comparisonKey(_ identifier: String) -> String {
        Locale(identifier: identifier).identifier(.bcp47)
    }

    static func options(for identifiers: [String]) -> [LanguageOption] {
        identifiers
            .map { LanguageOption(identifier: $0, label: label(for: $0)) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    static func suggested() async -> String? {
        async let equivalent = AppleDictationEngine.systemEquivalentLocale()
        async let installed = AppleDictationEngine.installedLocales()
        return suggested(
            systemEquivalent: await equivalent?.identifier,
            preferred: Locale.preferredLanguages,
            installed: await installed.map(\.identifier)
        )
    }

    static func suggested(systemEquivalent: String?, preferred: [String], installed: [String]) -> String? {
        let sortedInstalled = installed.sorted()
        guard !sortedInstalled.isEmpty else { return nil }
        if let systemEquivalent {
            let target = Locale(identifier: systemEquivalent).identifier(.bcp47)
            if let match = sortedInstalled.first(where: { Locale(identifier: $0).identifier(.bcp47) == target }) {
                return match
            }
        }
        let installedByCode = sortedInstalled.map { ($0, Locale(identifier: $0).language.languageCode?.identifier) }
        for preferredIdentifier in preferred {
            guard let code = Locale(identifier: preferredIdentifier).language.languageCode?.identifier else { continue }
            if let match = installedByCode.first(where: { $0.1 == code })?.0 {
                return match
            }
        }
        return sortedInstalled.first
    }

    // A stored identifier missing from the list stays visible instead of the picker silently showing nothing.
    // nil options means the installed list is still loading, so nothing is flagged as not installed yet.
    static func displayed(_ options: [LanguageOption]?, selected: String) -> [LanguageOption] {
        let loaded = options ?? []
        guard selected != ShortcutBinding.unsetLanguage,
              !loaded.contains(where: { $0.identifier == selected }) else { return loaded }
        let name = label(for: selected)
        return loaded + [LanguageOption(identifier: selected, label: options == nil ? name : name + notInstalledSuffix)]
    }
}
