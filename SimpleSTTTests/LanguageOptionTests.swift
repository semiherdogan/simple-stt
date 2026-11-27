import Testing
@testable import SimpleSTT

struct LanguageOptionTests {
    private static let unset = ShortcutBinding.unsetLanguage
    private static let installed = [LanguageOption(identifier: "en_US", label: "English (United States)")]

    @Test func installedSelectionAddsNothing() {
        #expect(LanguageOption.displayed(Self.installed, selected: "en_US") == Self.installed)
    }

    @Test func unsetSelectionWithLoadedListAddsNothing() {
        #expect(LanguageOption.displayed(Self.installed, selected: Self.unset) == Self.installed)
    }

    @Test func unsetSelectionWhileLoadingReturnsEmpty() {
        #expect(LanguageOption.displayed(nil, selected: Self.unset).isEmpty)
    }

    @Test func missingSelectionIsAppendedAsNotInstalled() throws {
        let options = LanguageOption.displayed(Self.installed, selected: "de_DE")
        let appended = try #require(options.last)
        #expect(options.count == Self.installed.count + 1)
        #expect(appended.identifier == "de_DE")
        #expect(appended.label.hasSuffix(LanguageOption.notInstalledSuffix))
    }

    @Test func selectionIsNotFlaggedWhileLoading() throws {
        let options = LanguageOption.displayed(nil, selected: "de_DE")
        let only = try #require(options.first)
        #expect(options.count == 1)
        #expect(!only.label.hasSuffix(LanguageOption.notInstalledSuffix))
    }

    @Test func suggestedPicksInstalledSystemEquivalent() {
        let result = LanguageOption.suggested(
            systemEquivalent: "en_AU",
            preferred: ["en-TR", "tr-TR"],
            installed: ["en_AU", "en_US", "tr_TR"]
        )
        #expect(result == "en_AU")
    }

    @Test func suggestedMatchesSystemEquivalentAcrossSeparators() {
        let result = LanguageOption.suggested(
            systemEquivalent: "en-US",
            preferred: [],
            installed: ["tr_TR", "en_US"]
        )
        #expect(result == "en_US")
    }

    @Test func suggestedFallsBackToPreferredLanguageMatch() {
        let result = LanguageOption.suggested(
            systemEquivalent: "en_GB",
            preferred: ["tr-TR"],
            installed: ["en_US", "tr_TR"]
        )
        #expect(result == "tr_TR")
    }

    @Test func suggestedMatchesPreferredLanguageAcrossSeparators() {
        let result = LanguageOption.suggested(
            systemEquivalent: nil,
            preferred: ["en-TR", "tr-TR"],
            installed: ["tr_TR", "en_US"]
        )
        #expect(result == "en_US")
    }

    @Test func suggestedFallsBackToFirstSortedInstalled() {
        let result = LanguageOption.suggested(
            systemEquivalent: "de_DE",
            preferred: ["fr-FR"],
            installed: ["tr_TR", "en_US"]
        )
        #expect(result == "en_US")
    }

    @Test func suggestedReturnsNilWhenNothingInstalled() {
        let result = LanguageOption.suggested(
            systemEquivalent: "en_US",
            preferred: ["en-US"],
            installed: []
        )
        #expect(result == nil)
    }

    @Test func suggestedPreferredBranchIsIndependentOfInstalledOrder() {
        let first = LanguageOption.suggested(
            systemEquivalent: nil,
            preferred: ["en-TR"],
            installed: ["en_US", "en_AU"]
        )
        let second = LanguageOption.suggested(
            systemEquivalent: nil,
            preferred: ["en-TR"],
            installed: ["en_AU", "en_US"]
        )
        #expect(first == "en_AU")
        #expect(first == second)
    }

    @Test func suggestedSkipsPreferredEntryWithoutLanguageCode() {
        let result = LanguageOption.suggested(
            systemEquivalent: nil,
            preferred: ["", "tr-TR"],
            installed: ["en_US", "tr_TR"]
        )
        #expect(result == "tr_TR")
    }

    @Test func suggestedMatchesPreferredScriptSubtagByLanguageCode() {
        let result = LanguageOption.suggested(
            systemEquivalent: nil,
            preferred: ["zh-Hans-CN"],
            installed: ["en_US", "zh_CN"]
        )
        #expect(result == "zh_CN")
    }
}
