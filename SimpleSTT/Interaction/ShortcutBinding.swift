import Foundation

struct ShortcutBinding: Codable, Identifiable, Equatable, Sendable {
    // Means "use the default language setting".
    static let defaultLanguage = ""
    static let keySeparator = " + "

    var id: UUID
    var keys: Set<ModifierKey>
    var language: String

    init(id: UUID = UUID(), keys: Set<ModifierKey> = [], language: String = ShortcutBinding.defaultLanguage) {
        self.id = id
        self.keys = keys
        self.language = language
    }

    var displayName: String {
        ModifierKey.allCases.filter(keys.contains).map(\.displayName).joined(separator: Self.keySeparator)
    }
}

extension Array where Element == ShortcutBinding {
    // Empty key sets never match; with duplicate key sets the first binding wins.
    func firstMatch(for pressed: Set<ModifierKey>) -> ShortcutBinding? {
        guard !pressed.isEmpty else { return nil }
        return first { $0.keys == pressed }
    }
}
