import Foundation
import Testing
@testable import SimpleSTT

@MainActor
struct SettingsStoreTests {
    private static let suitePrefix = "SimpleSTTTests.SettingsStore."

    private func withIsolatedDefaults(_ body: (UserDefaults, String) throws -> Void) rethrows {
        let name = Self.suitePrefix + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults, name)
    }

    @Test func overlayPositionDefaultsToNotch() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).overlayPosition == .notch)
        }
    }

    @Test func overlayPositionPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).overlayPosition = .topCenter
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.overlayPosition) == OverlayPosition.topCenter.rawValue)
            #expect(SettingsStore(defaults: defaults).overlayPosition == .topCenter)
        }
    }

    @Test func unknownStoredOverlayPositionFallsBackToDefault() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("bottom", forKey: SettingsStore.DefaultsKey.overlayPosition)
            #expect(SettingsStore(defaults: defaults).overlayPosition == SettingsStore.defaultOverlayPosition)
        }
    }

    @Test func engineKindDefaultsToAppleDictation() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).engineKind == .appleDictation)
        }
    }

    @Test func engineKindPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).engineKind = .openAICompatible
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.engineKind) == TranscriptionEngineKind.openAICompatible.rawValue)
            #expect(SettingsStore(defaults: defaults).engineKind == .openAICompatible)
        }
    }

    @Test func lowersOutputWhileRecordingDefaultsToFalse() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).lowersOutputWhileRecording == SettingsStore.defaultLowersOutputWhileRecording)
            #expect(!SettingsStore.defaultLowersOutputWhileRecording)
        }
    }

    @Test func lowersOutputWhileRecordingPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).lowersOutputWhileRecording = true
            #expect(defaults.bool(forKey: SettingsStore.DefaultsKey.lowersOutputWhileRecording))
            #expect(SettingsStore(defaults: defaults).lowersOutputWhileRecording)
        }
    }

    @Test func onboardingDefaultsToNotCompleted() {
        withIsolatedDefaults { defaults, _ in
            #expect(!SettingsStore(defaults: defaults).hasCompletedOnboarding)
        }
    }

    @Test func onboardingCompletionPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).hasCompletedOnboarding = true
            #expect(defaults.bool(forKey: SettingsStore.DefaultsKey.hasCompletedOnboarding))
            #expect(SettingsStore(defaults: defaults).hasCompletedOnboarding)
        }
    }

    @Test func unknownStoredEngineKindFallsBackToDefault() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("unknown", forKey: SettingsStore.DefaultsKey.engineKind)
            #expect(SettingsStore(defaults: defaults).engineKind == SettingsStore.defaultEngineKind)
        }
    }

    @Test func noStoredEngineWithConfiguredEndpointInfersOpenAICompatible() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("https://api.example.com/v1", forKey: SettingsStore.DefaultsKey.endpoint)
            #expect(SettingsStore(defaults: defaults).engineKind == .openAICompatible)
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.engineKind) == nil)
        }
    }

    @Test func noStoredEngineWithWhitespaceEndpointGivesAppleDictation() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("  \n\t ", forKey: SettingsStore.DefaultsKey.endpoint)
            #expect(SettingsStore(defaults: defaults).engineKind == .appleDictation)
        }
    }

    @Test func storedAppleDictationWithConfiguredEndpointStaysAppleDictation() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("https://api.example.com/v1", forKey: SettingsStore.DefaultsKey.endpoint)
            defaults.set(TranscriptionEngineKind.appleDictation.rawValue, forKey: SettingsStore.DefaultsKey.engineKind)
            #expect(SettingsStore(defaults: defaults).engineKind == .appleDictation)
        }
    }

    @Test func storedOpenAICompatibleWithNoEndpointStaysOpenAICompatible() {
        withIsolatedDefaults { defaults, _ in
            defaults.set(TranscriptionEngineKind.openAICompatible.rawValue, forKey: SettingsStore.DefaultsKey.engineKind)
            #expect(SettingsStore(defaults: defaults).engineKind == .openAICompatible)
        }
    }

    @Test func unknownStoredEngineKindWithConfiguredEndpointInfersOpenAICompatible() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("unknown", forKey: SettingsStore.DefaultsKey.engineKind)
            defaults.set("https://api.example.com/v1", forKey: SettingsStore.DefaultsKey.endpoint)
            #expect(SettingsStore(defaults: defaults).engineKind == .openAICompatible)
        }
    }

    @Test func shortcutsDefaultToRightCommandWithUnsetLanguage() {
        withIsolatedDefaults { defaults, _ in
            let shortcuts = SettingsStore(defaults: defaults).shortcuts
            #expect(shortcuts.count == 1)
            #expect(shortcuts.first?.keys == [.rightCommand])
            #expect(shortcuts.first?.language == ShortcutBinding.unsetLanguage)
        }
    }

    @Test func unsetBindingMigratesFromLegacyDictationLanguage() throws {
        try withIsolatedDefaults { defaults, _ in
            let stored = [ShortcutBinding(keys: [.rightCommand]), ShortcutBinding(keys: [.rightOption], language: "en_US")]
            defaults.set(try JSONEncoder().encode(stored), forKey: SettingsStore.DefaultsKey.shortcuts)
            defaults.set("tr_TR", forKey: SettingsStore.DefaultsKey.legacyDictationLanguage)

            let shortcuts = SettingsStore(defaults: defaults).shortcuts

            #expect(shortcuts.map(\.language) == ["tr_TR", "en_US"])
        }
    }

    @Test func emptyLegacyDictationLanguageLeavesBindingUnset() throws {
        try withIsolatedDefaults { defaults, _ in
            let stored = [ShortcutBinding(keys: [.rightCommand])]
            defaults.set(try JSONEncoder().encode(stored), forKey: SettingsStore.DefaultsKey.shortcuts)
            defaults.set("", forKey: SettingsStore.DefaultsKey.legacyDictationLanguage)

            let shortcuts = SettingsStore(defaults: defaults).shortcuts

            #expect(shortcuts.map(\.language) == [ShortcutBinding.unsetLanguage])
        }
    }

    @Test func fillUnsetLanguagesFillsOnlyUnsetRows() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.shortcuts = [
                ShortcutBinding(keys: [.rightCommand]),
                ShortcutBinding(keys: [.rightOption], language: "tr_TR"),
            ]

            store.fillUnsetLanguages(with: "en_US")

            #expect(store.shortcuts.map(\.language) == ["en_US", "tr_TR"])
        }
    }

    @Test func fillUnsetLanguagesWithNilChangesNothing() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.shortcuts = [ShortcutBinding(keys: [.rightCommand])]

            store.fillUnsetLanguages(with: nil)

            #expect(store.shortcuts.map(\.language) == [ShortcutBinding.unsetLanguage])
        }
    }

    @Test func fillUnsetLanguagesWithEmptySuggestionChangesNothing() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.shortcuts = [
                ShortcutBinding(keys: [.rightCommand]),
                ShortcutBinding(keys: [.rightOption], language: "tr_TR"),
            ]

            store.fillUnsetLanguages(with: "")

            #expect(store.shortcuts.map(\.language) == [ShortcutBinding.unsetLanguage, "tr_TR"])
        }
    }

    @Test(arguments: [ModifierKey.rightCommand, .rightOption, .rightControl])
    func shortcutsMigrateFromLegacyKey(key: ModifierKey) {
        withIsolatedDefaults { defaults, _ in
            defaults.set(key.rawValue, forKey: SettingsStore.DefaultsKey.legacyPushToTalkKey)
            let shortcuts = SettingsStore(defaults: defaults).shortcuts
            #expect(shortcuts.map(\.keys) == [[key]])
            #expect(shortcuts.first?.language == ShortcutBinding.unsetLanguage)
        }
    }

    @Test func invalidLegacyKeyMigratesToRightCommand() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("capsLock", forKey: SettingsStore.DefaultsKey.legacyPushToTalkKey)
            #expect(SettingsStore(defaults: defaults).shortcuts.map(\.keys) == [[.rightCommand]])
        }
    }

    @Test func storedShortcutsWinOverLegacyKey() {
        withIsolatedDefaults { defaults, _ in
            defaults.set(ModifierKey.rightOption.rawValue, forKey: SettingsStore.DefaultsKey.legacyPushToTalkKey)
            let stored = [ShortcutBinding(keys: [.leftShift, .function], language: "tr_TR")]
            SettingsStore(defaults: defaults).shortcuts = stored
            #expect(SettingsStore(defaults: defaults).shortcuts == stored)
        }
    }

    @Test func shortcutsPersist() {
        withIsolatedDefaults { defaults, _ in
            let stored = [
                ShortcutBinding(keys: [.rightCommand]),
                ShortcutBinding(keys: [.rightCommand, .rightShift], language: "tr_TR"),
                ShortcutBinding(),
            ]
            SettingsStore(defaults: defaults).shortcuts = stored
            #expect(defaults.data(forKey: SettingsStore.DefaultsKey.shortcuts) != nil)
            #expect(SettingsStore(defaults: defaults).shortcuts == stored)
        }
    }

    @Test func corruptShortcutsFallBackToDefaultBinding() {
        withIsolatedDefaults { defaults, _ in
            defaults.set(Data("not json".utf8), forKey: SettingsStore.DefaultsKey.shortcuts)
            let shortcuts = SettingsStore(defaults: defaults).shortcuts
            #expect(shortcuts.map(\.keys) == [[.rightCommand]])
            #expect(shortcuts.first?.language == ShortcutBinding.unsetLanguage)
        }
    }

    @Test func emptyStoredShortcutsFallBackToDefaultBinding() throws {
        try withIsolatedDefaults { defaults, _ in
            let data = try JSONEncoder().encode([ShortcutBinding]())
            defaults.set(data, forKey: SettingsStore.DefaultsKey.shortcuts)
            let shortcuts = SettingsStore(defaults: defaults).shortcuts
            #expect(shortcuts.map(\.keys) == [[.rightCommand]])
            #expect(shortcuts.first?.language == ShortcutBinding.unsetLanguage)
        }
    }

    @Test func onlyEmptyRowShortcutsFallBackToDefaultBinding() throws {
        try withIsolatedDefaults { defaults, _ in
            let data = try JSONEncoder().encode([ShortcutBinding(), ShortcutBinding()])
            defaults.set(data, forKey: SettingsStore.DefaultsKey.shortcuts)
            let shortcuts = SettingsStore(defaults: defaults).shortcuts
            #expect(shortcuts.map(\.keys) == [[.rightCommand]])
            #expect(shortcuts.first?.language == ShortcutBinding.unsetLanguage)
        }
    }

    @Test(arguments: TranscriptionEngineKind.allCases)
    func engineKindDisplayNameIsNotEmpty(kind: TranscriptionEngineKind) {
        #expect(!kind.displayName.isEmpty)
    }

    @Test(arguments: OverlayPosition.allCases)
    func displayNameIsNotEmpty(position: OverlayPosition) {
        #expect(!position.displayName.isEmpty)
    }
}
