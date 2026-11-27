import Foundation

protocol SecretStorage: Sendable {
    func read() throws -> String?
    func save(_ value: String) throws
    func delete() throws
}

extension KeychainStore: SecretStorage {}

enum CustomHeaderStoreError: LocalizedError, Equatable {
    case corruptData

    var errorDescription: String? {
        switch self {
        case .corruptData:
            "The stored custom headers could not be read."
        }
    }
}

struct CustomHeaderStore: Sendable {
    private let storage: any SecretStorage

    init(storage: any SecretStorage) {
        self.storage = storage
    }

    func load() throws -> [CustomHeader] {
        let stored: String?
        do {
            stored = try storage.read()
        } catch KeychainError.invalidData {
            throw CustomHeaderStoreError.corruptData
        }
        guard let stored else { return [] }
        do {
            return try JSONDecoder().decode([CustomHeader].self, from: Data(stored.utf8))
        } catch {
            throw CustomHeaderStoreError.corruptData
        }
    }

    func delete() throws {
        try storage.delete()
    }

    func save(_ headers: [CustomHeader]) throws {
        guard !headers.isEmpty else {
            try delete()
            return
        }
        let data = try JSONEncoder().encode(headers)
        try storage.save(String(decoding: data, as: UTF8.self))
    }
}
