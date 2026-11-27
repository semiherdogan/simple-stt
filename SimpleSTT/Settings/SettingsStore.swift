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
        static let prompt = "settings.prompt"
        static let pushToTalkKey = "settings.pushToTalkKey"
        static let overlayPosition = "settings.overlayPosition"
        static let restoreClipboard = "settings.restoreClipboard"
    }

    static let defaultPushToTalkKey = PushToTalkKey.rightCommand
    static let defaultOverlayPosition = OverlayPosition.notch
    nonisolated static let defaultRestoreClipboard = true

    @ObservationIgnored private let defaults: UserDefaults

    var endpoint: String {
        didSet { defaults.set(endpoint, forKey: DefaultsKey.endpoint) }
    }

    var model: String {
        didSet { defaults.set(model, forKey: DefaultsKey.model) }
    }

    var prompt: String {
        didSet { defaults.set(prompt, forKey: DefaultsKey.prompt) }
    }

    var pushToTalkKey: PushToTalkKey {
        didSet { defaults.set(pushToTalkKey.rawValue, forKey: DefaultsKey.pushToTalkKey) }
    }

    var overlayPosition: OverlayPosition {
        didSet { defaults.set(overlayPosition.rawValue, forKey: DefaultsKey.overlayPosition) }
    }

    var restoreClipboard: Bool {
        didSet { defaults.set(restoreClipboard, forKey: DefaultsKey.restoreClipboard) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        endpoint = defaults.string(forKey: DefaultsKey.endpoint) ?? ""
        model = defaults.string(forKey: DefaultsKey.model) ?? ""
        prompt = defaults.string(forKey: DefaultsKey.prompt) ?? ""
        pushToTalkKey = defaults.string(forKey: DefaultsKey.pushToTalkKey).flatMap(PushToTalkKey.init(rawValue:))
            ?? Self.defaultPushToTalkKey
        overlayPosition = defaults.string(forKey: DefaultsKey.overlayPosition).flatMap(OverlayPosition.init(rawValue:))
            ?? Self.defaultOverlayPosition
        restoreClipboard = defaults.object(forKey: DefaultsKey.restoreClipboard) as? Bool
            ?? Self.defaultRestoreClipboard
    }

    var resolvedEndpoint: Result<URL, EndpointError> {
        Result { try EndpointResolver.resolve(endpoint) }.mapError { $0 as? EndpointError ?? .invalidURL }
    }

    var trimmedModel: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var requestPrompt: String? {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func validatedEndpointAndModel() throws -> (endpoint: URL, model: String) {
        guard case .success(let url) = resolvedEndpoint else { throw ConfigurationError.invalidEndpoint }
        guard !trimmedModel.isEmpty else { throw ConfigurationError.missingModel }
        return (url, trimmedModel)
    }
}
