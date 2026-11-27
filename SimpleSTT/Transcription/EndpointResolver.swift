import Foundation

enum EndpointError: Error, Equatable {
    case invalidURL
    case insecureScheme
}

enum EndpointResolver {
    static let transcriptionPath = "/audio/transcriptions"
    static let secureScheme = "https"
    static let localScheme = "http"
    static let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]

    static func resolve(_ input: String) throws -> URL {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard !text.isEmpty,
              var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              let rawHost = components.host?.lowercased(),
              !rawHost.isEmpty
        else {
            throw EndpointError.invalidURL
        }
        // URLComponents may keep the brackets around IPv6 literals.
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))

        guard scheme == secureScheme || (scheme == localScheme && localHosts.contains(host)) else {
            if scheme == localScheme { throw EndpointError.insecureScheme }
            throw EndpointError.invalidURL
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if !path.hasSuffix(transcriptionPath) {
            path += transcriptionPath
        }
        components.path = path

        guard let url = components.url else { throw EndpointError.invalidURL }
        return url
    }
}
