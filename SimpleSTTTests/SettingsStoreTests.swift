import Foundation
import Testing
@testable import SimpleSTT

@MainActor
struct SettingsStoreTests {
    private static let suitePrefix = "SimpleSTTTests.SettingsStore."

    private func withIsolatedDefaults(_ body: (UserDefaults, String) -> Void) {
        let name = Self.suitePrefix + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults, name)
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

    @Test func promptDefaultsToEmpty() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            #expect(store.prompt.isEmpty)
            #expect(store.requestPrompt == nil)
        }
    }

    @Test func promptPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).prompt = "Şişli"
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.prompt) == "Şişli")
            #expect(SettingsStore(defaults: defaults).prompt == "Şişli")
        }
    }

    @Test func requestPromptIsNilForEmptyPrompt() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.prompt = ""
            #expect(store.requestPrompt == nil)
        }
    }

    @Test func requestPromptIsNilForWhitespaceAndNewlineOnlyPrompt() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.prompt = " \n\t  \n "
            #expect(store.requestPrompt == nil)
        }
    }

    @Test func requestPromptStripsSurroundingWhitespaceKeepsInternal() {
        withIsolatedDefaults { defaults, _ in
            let store = SettingsStore(defaults: defaults)
            store.prompt = " \n\t Çağrı\nKubernetes  x \n "
            #expect(store.requestPrompt == "Çağrı\nKubernetes  x")
        }
    }

    @Test func engineKindDefaultsToOpenAICompatible() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).engineKind == .openAICompatible)
        }
    }

    @Test func engineKindPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).engineKind = .appleDictation
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.engineKind) == TranscriptionEngineKind.appleDictation.rawValue)
            #expect(SettingsStore(defaults: defaults).engineKind == .appleDictation)
        }
    }

    @Test func unknownStoredEngineKindFallsBackToDefault() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("unknown", forKey: SettingsStore.DefaultsKey.engineKind)
            #expect(SettingsStore(defaults: defaults).engineKind == SettingsStore.defaultEngineKind)
        }
    }

    @Test func dictationLanguageDefaultsToEmpty() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).dictationLanguage.isEmpty)
        }
    }

    @Test func dictationLanguagePersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).dictationLanguage = "tr_TR"
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.dictationLanguage) == "tr_TR")
            #expect(SettingsStore(defaults: defaults).dictationLanguage == "tr_TR")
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
