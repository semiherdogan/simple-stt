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
        static let dictationLanguage = "settings.dictationLanguage"
    }

    static let defaultShortcutKey = ModifierKey.rightCommand
    static let defaultOverlayPosition = OverlayPosition.notch
    static let defaultEngineKind = TranscriptionEngineKind.openAICompatible
    static let defaultDictationLanguage = AppleDictationEngine.systemLanguage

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

    // A locale identifier; the system language marker means "follow the system".
    var dictationLanguage: String {
        didSet { defaults.set(dictationLanguage, forKey: DefaultsKey.dictationLanguage) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        endpoint = defaults.string(forKey: DefaultsKey.endpoint) ?? ""
        model = defaults.string(forKey: DefaultsKey.model) ?? ""
        shortcuts = Self.loadShortcuts(from: defaults)
        overlayPosition = defaults.string(forKey: DefaultsKey.overlayPosition).flatMap(OverlayPosition.init(rawValue:))
            ?? Self.defaultOverlayPosition
        engineKind = defaults.string(forKey: DefaultsKey.engineKind).flatMap(TranscriptionEngineKind.init(rawValue:))
            ?? Self.defaultEngineKind
        dictationLanguage = defaults.string(forKey: DefaultsKey.dictationLanguage) ?? Self.defaultDictationLanguage
    }

    private static func loadShortcuts(from defaults: UserDefaults) -> [ShortcutBinding] {
        if let data = defaults.data(forKey: DefaultsKey.shortcuts),
           let stored = try? JSONDecoder().decode([ShortcutBinding].self, from: data),
           stored.contains(where: { !$0.keys.isEmpty }) {
            return stored
        }
        let legacyKey = defaults.string(forKey: DefaultsKey.legacyPushToTalkKey).flatMap(ModifierKey.init(rawValue:))
        return [ShortcutBinding(keys: [legacyKey ?? defaultShortcutKey])]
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
