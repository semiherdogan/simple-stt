import Foundation
import Testing
@testable import SimpleSTT

@MainActor
struct LiveTranscriptionEngineProviderTests {
    private static let suitePrefix = "SimpleSTTTests.LiveTranscriptionEngineProvider."
    private static let endpoint = "https://api.example.com/v1"
    private static let model = "test-model"
    private static let language = "tr_TR"
    private static let overrideLanguage = "en_US"

    private struct Fixture {
        let settings: SettingsStore
        let keychain: InMemorySecretStorage
        let headerStorage: InMemorySecretStorage
        let provider: LiveTranscriptionEngineProvider
    }

    private func withFixture(_ body: (Fixture) throws -> Void) rethrows {
        let name = Self.suitePrefix + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        let keychain = InMemorySecretStorage(value: "fake-key")
        let headerStorage = InMemorySecretStorage()
        let provider = LiveTranscriptionEngineProvider(
            settings: settings,
            keychain: keychain,
            headerStore: CustomHeaderStore(storage: headerStorage)
        )
        try body(Fixture(settings: settings, keychain: keychain, headerStorage: headerStorage, provider: provider))
    }

    @Test func appleDictationNeedsNoEndpointOrModel() throws {
        try withFixture { fixture in
            fixture.settings.engineKind = .appleDictation
            fixture.settings.endpoint = ""
            fixture.settings.model = ""

            try fixture.provider.validateConfiguration()
        }
    }

    @Test func appleDictationEngineSkipsKeychainAndHeaders() throws {
        try withFixture { fixture in
            fixture.settings.engineKind = .appleDictation
            fixture.settings.dictationLanguage = Self.language

            let engine = try #require(try fixture.provider.makeEngine(language: nil) as? AppleDictationEngine)

            #expect(engine.languageIdentifier == Self.language)
            #expect(fixture.keychain.readCount == 0)
            #expect(fixture.headerStorage.readCount == 0)
        }
    }

    @Test func appleDictationEngineUsesLanguageOverride() throws {
        try withFixture { fixture in
            fixture.settings.engineKind = .appleDictation
            fixture.settings.dictationLanguage = Self.language

            let engine = try #require(
                try fixture.provider.makeEngine(language: Self.overrideLanguage) as? AppleDictationEngine
            )

            #expect(engine.languageIdentifier == Self.overrideLanguage)
        }
    }

    @Test func openAICompatibleStillRequiresEndpoint() {
        withFixture { fixture in
            fixture.settings.engineKind = .openAICompatible
            fixture.settings.model = Self.model

            #expect(throws: ConfigurationError.invalidEndpoint) {
                try fixture.provider.validateConfiguration()
            }
        }
    }

    @Test func openAICompatibleStillRequiresModel() {
        withFixture { fixture in
            fixture.settings.engineKind = .openAICompatible
            fixture.settings.endpoint = Self.endpoint

            #expect(throws: ConfigurationError.missingModel) {
                try fixture.provider.validateConfiguration()
            }
        }
    }

    @Test func openAICompatibleEngineReadsKeychainAndHeaders() throws {
        try withFixture { fixture in
            fixture.settings.engineKind = .openAICompatible
            fixture.settings.endpoint = Self.endpoint
            fixture.settings.model = Self.model

            try fixture.provider.validateConfiguration()
            _ = try #require(try fixture.provider.makeEngine(language: Self.overrideLanguage) as? OpenAICompatibleEngine)

            #expect(fixture.keychain.readCount == 1)
            #expect(fixture.headerStorage.readCount == 1)
        }
    }
}
