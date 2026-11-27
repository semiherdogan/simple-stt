import Testing
@testable import SimpleSTT

struct LanguageOptionTests {
    private static let marker = ShortcutBinding.defaultLanguage
    private static let installed = [LanguageOption(identifier: "en_US", label: "English (United States)")]

    @Test func installedSelectionAddsNothing() {
        #expect(LanguageOption.displayed(Self.installed, selected: "en_US", defaultMarker: Self.marker) == Self.installed)
    }

    @Test func defaultSelectionAddsNothing() {
        #expect(LanguageOption.displayed(Self.installed, selected: Self.marker, defaultMarker: Self.marker) == Self.installed)
    }

    @Test func missingSelectionIsAppendedAsNotInstalled() throws {
        let options = LanguageOption.displayed(Self.installed, selected: "de_DE", defaultMarker: Self.marker)
        let appended = try #require(options.last)
        #expect(options.count == Self.installed.count + 1)
        #expect(appended.identifier == "de_DE")
        #expect(appended.label.hasSuffix(LanguageOption.notInstalledSuffix))
    }

    @Test func selectionIsNotFlaggedWhileLoading() throws {
        let options = LanguageOption.displayed(nil, selected: "de_DE", defaultMarker: Self.marker)
        let only = try #require(options.first)
        #expect(options.count == 1)
        #expect(!only.label.hasSuffix(LanguageOption.notInstalledSuffix))
    }
}
