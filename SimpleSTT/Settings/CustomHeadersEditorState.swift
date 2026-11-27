import Foundation

struct CustomHeadersEditorState: Equatable {
    var headers: [CustomHeader] = []
    // nil until a read or reset succeeds, and again after any failed read, so a failed read never overwrites the stored headers.
    private var storedHeaders: [CustomHeader]?
    private(set) var error: String?
    private var hasCorruptData = false

    var canSave: Bool { storedHeaders != nil }
    var canReset: Bool { hasCorruptData }

    mutating func load(from store: CustomHeaderStore) {
        do {
            let loaded = try store.load()
            headers = loaded
            storedHeaders = loaded
            hasCorruptData = false
            error = nil
        } catch {
            storedHeaders = nil
            hasCorruptData = (error as? CustomHeaderStoreError) == .corruptData
            self.error = error.localizedDescription
        }
    }

    mutating func save(to store: CustomHeaderStore) {
        guard let storedHeaders, storedHeaders != headers else { return }
        do {
            try store.save(headers)
            self.storedHeaders = headers
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    mutating func reset(using store: CustomHeaderStore) {
        guard canReset else { return }
        do {
            try store.delete()
            headers = []
            storedHeaders = []
            hasCorruptData = false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
