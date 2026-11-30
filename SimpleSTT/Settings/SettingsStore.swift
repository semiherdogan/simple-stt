import Foundation
import Observation

enum ConfigurationError: LocalizedError {
    case invalidEndpoint
    case missingModel
    case invalidHeaders

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            "The endpoint is missing or invalid. Open Settings to configure it."
        case .missingModel:
            "No model is set. Open Settings to configure it."
        case .invalidHeaders:
            "The custom headers are invalid. Open Settings to fix them."
        }
    }
}

extension EndpointError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Enter a valid https URL."
        case .insecureScheme:
            "Plain http is only allowed for localhost."
        }
    }
}

@MainActor
@Observable
final class SettingsStore {
    enum DefaultsKey {
        static let endpoint = "settings.endpoint"
        static let model = "settings.model"
        // Pre-shortcut single key setting, read only to migrate into shortcuts.
        static let legacyPushToTalkKey = "settings.pushToTalkKey"
        static let shortcuts = "settings.shortcuts"
        static let overlayPosition = "settings.overlayPosition"
        static let engineKind = "settings.engineKind"
        // Pre-per-shortcut global language setting, read only to migrate into shortcuts.
        static let legacyDictationLanguage = "settings.dictationLanguage"
        static let hasCompletedOnboarding = "settings.hasCompletedOnboarding"
        static let lowersOutputWhileRecording = "settings.lowersOutputWhileRecording"
    }

    static let defaultShortcutKey = ModifierKey.rightCommand
    static let defaultOverlayPosition = OverlayPosition.notch
    static let defaultEngineKind = TranscriptionEngineKind.appleDictation
    static let defaultHasCompletedOnboarding = false
    static let defaultLowersOutputWhileRecording = false

    @ObservationIgnored private let defaults: UserDefaults

    var endpoint: String {
        didSet { defaults.set(endpoint, forKey: DefaultsKey.endpoint) }
    }

    var model: String {
        didSet { defaults.set(model, forKey: DefaultsKey.model) }
    }

    var shortcuts: [ShortcutBinding] {
        didSet {
            guard let data = try? JSONEncoder().encode(shortcuts) else { return }
            defaults.set(data, forKey: DefaultsKey.shortcuts)
        }
    }

    var overlayPosition: OverlayPosition {
        didSet { defaults.set(overlayPosition.rawValue, forKey: DefaultsKey.overlayPosition) }
    }

    var engineKind: TranscriptionEngineKind {
        didSet { defaults.set(engineKind.rawValue, forKey: DefaultsKey.engineKind) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: DefaultsKey.hasCompletedOnboarding) }
    }

    var lowersOutputWhileRecording: Bool {
        didSet { defaults.set(lowersOutputWhileRecording, forKey: DefaultsKey.lowersOutputWhileRecording) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let loadedEndpoint = defaults.string(forKey: DefaultsKey.endpoint) ?? ""
        endpoint = loadedEndpoint
        model = defaults.string(forKey: DefaultsKey.model) ?? ""
        shortcuts = Self.loadShortcuts(from: defaults)
        overlayPosition = defaults.string(forKey: DefaultsKey.overlayPosition).flatMap(OverlayPosition.init(rawValue:))
            ?? Self.defaultOverlayPosition
        engineKind = Self.resolvedEngineKind(
            storedRawValue: defaults.string(forKey: DefaultsKey.engineKind),
            endpoint: loadedEndpoint
        )
        hasCompletedOnboarding = defaults.object(forKey: DefaultsKey.hasCompletedOnboarding) as? Bool
            ?? Self.defaultHasCompletedOnboarding
        lowersOutputWhileRecording = defaults.object(forKey: DefaultsKey.lowersOutputWhileRecording) as? Bool
            ?? Self.defaultLowersOutputWhileRecording
    }

    // Infer the remote engine for upgraded installs that saved an endpoint before engineKind existed.
    static func resolvedEngineKind(storedRawValue: String?, endpoint: String) -> TranscriptionEngineKind {
        if let stored = storedRawValue.flatMap(TranscriptionEngineKind.init(rawValue:)) {
            return stored
        }
        let hasEndpoint = !endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasEndpoint ? .openAICompatible : defaultEngineKind
    }

    func fillUnsetLanguages(with suggestion: String?) {
        let updated = Self.fillingUnsetLanguages(in: shortcuts, with: suggestion)
        guard updated != shortcuts else { return }
        shortcuts = updated
    }

    private static func fillingUnsetLanguages(in bindings: [ShortcutBinding], with language: String?) -> [ShortcutBinding] {
        guard let language, !language.isEmpty else { return bindings }
        return bindings.map { binding in
            var updated = binding
            if updated.language == ShortcutBinding.unsetLanguage {
                updated.language = language
            }
            return updated
        }
    }

    private static func loadShortcuts(from defaults: UserDefaults) -> [ShortcutBinding] {
        let base: [ShortcutBinding]
        if let data = defaults.data(forKey: DefaultsKey.shortcuts),
           let stored = try? JSONDecoder().decode([ShortcutBinding].self, from: data),
           stored.contains(where: { !$0.keys.isEmpty }) {
            base = stored
        } else {
            let legacyKey = defaults.string(forKey: DefaultsKey.legacyPushToTalkKey).flatMap(ModifierKey.init(rawValue:))
            base = [ShortcutBinding(keys: [legacyKey ?? defaultShortcutKey])]
        }
        return fillingUnsetLanguages(in: base, with: defaults.string(forKey: DefaultsKey.legacyDictationLanguage))
    }

    var resolvedEndpoint: Result<URL, EndpointError> {
        Result { try EndpointResolver.resolve(endpoint) }.mapError { $0 as? EndpointError ?? .invalidURL }
    }

    var trimmedModel: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func validatedEndpointAndModel() throws -> (endpoint: URL, model: String) {
        guard case .success(let url) = resolvedEndpoint else { throw ConfigurationError.invalidEndpoint }
        guard !trimmedModel.isEmpty else { throw ConfigurationError.missingModel }
        return (url, trimmedModel)
    }
}
