import Foundation

struct CustomHeader: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var value: String
    var isEnabled: Bool

    init(id: UUID = UUID(), name: String = "", value: String = "", isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.value = value
        self.isEnabled = isEnabled
    }
}

struct HTTPHeaderField: Sendable, Equatable {
    let name: String
    let value: String
}

// Associated names are user-entered header names, never values.
enum CustomHeaderValidationError: Error, Equatable {
    case missingName
    case invalidName
    case reservedName(String)
    case missingValue(name: String)
    case invalidValue(name: String)
    case duplicateName(String)
}

extension CustomHeaderValidationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .missingName:
            "A header has a value but no name."
        // The invalid name is not echoed: a pasted "Name: value" line would otherwise leak the value.
        case .invalidName:
            "A header name contains characters that are not allowed."
        case .reservedName(let name):
            "\(name) is set by the app and cannot be added as a custom header."
        case .missingValue(let name):
            "The header \(name) has no value."
        case .invalidValue(let name):
            "The value of \(name) contains line breaks or control characters."
        case .duplicateName(let name):
            "The header \(name) is enabled more than once."
        }
    }
}

enum CustomHeaderValidator {
    // Lowercased; the app or URLSession owns these.
    static let reservedNames: Set<String> = ["authorization", "content-type", "content-length", "host"]

    // RFC 7230 tchar.
    static let tokenCharacters: CharacterSet = {
        var set = CharacterSet(charactersIn: "a"..."z")
        set.insert(charactersIn: "A"..."Z")
        set.insert(charactersIn: "0"..."9")
        set.insert(charactersIn: "!#$%&'*+-.^_`|~")
        return set
    }()

    static let allowedValueControlCharacters: Set<Unicode.Scalar> = ["\t"]

    static func validate(_ headers: [CustomHeader]) throws(CustomHeaderValidationError) -> [HTTPHeaderField] {
        var fields: [HTTPHeaderField] = []
        var seenNames: Set<String> = []
        for header in headers where header.isEnabled {
            let name = trimmed(header.name)
            let value = trimmed(header.value)
            if name.isEmpty && value.isEmpty { continue }
            if let error = fieldError(name: name, value: value) { throw error }
            guard seenNames.insert(name.lowercased()).inserted else { throw .duplicateName(name) }
            fields.append(HTTPHeaderField(name: name, value: value))
        }
        return fields
    }

    // Per-row messages for the settings UI; duplicates are reported on the later rows.
    static func errors(in headers: [CustomHeader]) -> [CustomHeader.ID: CustomHeaderValidationError] {
        var errors: [CustomHeader.ID: CustomHeaderValidationError] = [:]
        var seenNames: Set<String> = []
        for header in headers where header.isEnabled {
            let name = trimmed(header.name)
            let value = trimmed(header.value)
            if name.isEmpty && value.isEmpty { continue }
            if let error = fieldError(name: name, value: value) {
                errors[header.id] = error
            } else if !seenNames.insert(name.lowercased()).inserted {
                errors[header.id] = .duplicateName(name)
            }
        }
        return errors
    }

    private static func fieldError(name: String, value: String) -> CustomHeaderValidationError? {
        guard !name.isEmpty else { return .missingName }
        guard name.unicodeScalars.allSatisfy(tokenCharacters.contains) else { return .invalidName }
        guard !reservedNames.contains(name.lowercased()) else { return .reservedName(name) }
        guard !value.isEmpty else { return .missingValue(name: name) }
        guard value.unicodeScalars.allSatisfy(isAllowedInValue) else { return .invalidValue(name: name) }
        return nil
    }

    private static func isAllowedInValue(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory != .control || allowedValueControlCharacters.contains(scalar)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
