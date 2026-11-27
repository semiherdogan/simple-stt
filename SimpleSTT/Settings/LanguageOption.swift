import Foundation

struct LanguageOption: Hashable, Sendable {
    static let notInstalledSuffix = " (not installed)"

    let identifier: String
    let label: String

    static func label(for identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    static func installed() async -> [LanguageOption] {
        await AppleDictationEngine.installedLocales()
            .map { LanguageOption(identifier: $0.identifier, label: label(for: $0.identifier)) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    // A stored identifier missing from the list stays visible instead of the picker silently showing nothing.
    // nil options means the installed list is still loading, so nothing is flagged as not installed yet.
    static func displayed(_ options: [LanguageOption]?, selected: String, defaultMarker: String) -> [LanguageOption] {
        let loaded = options ?? []
        guard selected != defaultMarker, !loaded.contains(where: { $0.identifier == selected }) else { return loaded }
        let name = label(for: selected)
        return loaded + [LanguageOption(identifier: selected, label: options == nil ? name : name + notInstalledSuffix)]
    }
}
