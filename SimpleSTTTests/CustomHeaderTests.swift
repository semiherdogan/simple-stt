import Foundation
import Testing
@testable import SimpleSTT

struct CustomHeaderValidatorTests {
    private static let secretValue = "fake-secret-value-123"

    private func header(_ name: String, _ value: String = secretValue, enabled: Bool = true) -> CustomHeader {
        CustomHeader(name: name, value: value, isEnabled: enabled)
    }

    private func expectError(_ headers: [CustomHeader], _ expected: CustomHeaderValidationError) {
        #expect(throws: expected) { try CustomHeaderValidator.validate(headers) }
    }

    @Test func validHeaderIsTrimmedAndReturned() throws {
        let fields = try CustomHeaderValidator.validate([header("  X-Example-Token \t", "  fake-token\n")])
        #expect(fields == [HTTPHeaderField(name: "X-Example-Token", value: "fake-token")])
    }

    @Test func tabInsideValueIsAllowed() throws {
        let fields = try CustomHeaderValidator.validate([header("X-Example", "a\tb")])
        #expect(fields == [HTTPHeaderField(name: "X-Example", value: "a\tb")])
    }

    @Test func blankRowIsIgnored() throws {
        let fields = try CustomHeaderValidator.validate([header("  ", " "), header("X-Example")])
        #expect(fields.map(\.name) == ["X-Example"])
        #expect(CustomHeaderValidator.errors(in: [header("", "")]).isEmpty)
    }

    @Test func disabledRowsAreNeitherSentNorValidated() throws {
        let fields = try CustomHeaderValidator.validate([
            header("X-Example-Off", enabled: false),
            header("bad name", "a\nb", enabled: false),
            header("Authorization", enabled: false),
        ])
        #expect(fields.isEmpty)
    }

    @Test(arguments: ["X Example", "X-Example:", "X-Ëxample", "X-Example\u{0}"])
    func invalidNameCharactersAreRejected(name: String) {
        expectError([header(name)], .invalidName)
    }

    @Test func valueWithoutNameIsRejected() {
        expectError([header("  ", "fake")], .missingName)
    }

    @Test func nameWithoutValueIsRejected() {
        expectError([header("X-Example", "  ")], .missingValue(name: "X-Example"))
    }

    @Test(arguments: ["a\rb", "a\nb", "a\u{0}b", "a\r\nX-Injected: 1"])
    func controlCharactersInValueAreRejected(value: String) {
        expectError([header("X-Example", value)], .invalidValue(name: "X-Example"))
    }

    @Test(arguments: ["authorization", "AUTHORIZATION", "Content-type", "CONTENT-LENGTH", "hOsT"])
    func reservedNamesAreRejected(name: String) {
        expectError([header(name)], .reservedName(name))
    }

    @Test func duplicateEnabledNamesAreRejected() {
        let headers = [header("X-Example"), header("x-EXAMPLE")]
        expectError(headers, .duplicateName("x-EXAMPLE"))
        #expect(CustomHeaderValidator.errors(in: headers) == [headers[1].id: .duplicateName("x-EXAMPLE")])
    }

    @Test func disabledDuplicateIsAllowed() throws {
        let fields = try CustomHeaderValidator.validate([header("X-Example"), header("x-example", enabled: false)])
        #expect(fields.count == 1)
    }

    @Test func oneInvalidEnabledRowRejectsTheWholeSet() {
        expectError([header("X-Valid"), header("X-Broken", "")], .missingValue(name: "X-Broken"))
    }

    @Test func errorsAreReportedPerRow() {
        let valid = header("X-Valid")
        let broken = header("bad name")
        #expect(CustomHeaderValidator.errors(in: [valid, broken]) == [broken.id: .invalidName])
    }

    @Test(arguments: [
        CustomHeaderValidationError.missingName,
        .invalidName,
        .reservedName("Authorization"),
        .missingValue(name: "X-Example"),
        .invalidValue(name: "X-Example"),
        .duplicateName("X-Example"),
    ])
    func descriptionsNeverContainTheValue(error: CustomHeaderValidationError) throws {
        let description = try #require(error.errorDescription)
        #expect(!description.isEmpty)
        #expect(!description.contains(Self.secretValue))
    }

    @Test func invalidNameDescriptionDoesNotEchoPastedLine() {
        let pasted = "X-Example: \(Self.secretValue)"
        #expect(throws: CustomHeaderValidationError.invalidName) {
            try CustomHeaderValidator.validate([header(pasted, "")])
        }
        #expect(CustomHeaderValidationError.invalidName.errorDescription?.contains(Self.secretValue) == false)
    }
}

final class InMemorySecretStorage: SecretStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    private var readError: (any Error)?
    private let deleteError: (any Error)?
    private(set) var deleteCount = 0
    private(set) var saveCount = 0
    private(set) var readCount = 0

    init(value: String? = nil, readError: (any Error)? = nil, deleteError: (any Error)? = nil) {
        self.value = value
        self.readError = readError
        self.deleteError = deleteError
    }

    var storedValue: String? { lock.withLock { value } }

    func setReadError(_ error: (any Error)?) {
        lock.withLock { readError = error }
    }

    func read() throws -> String? {
        try lock.withLock {
            readCount += 1
            if let readError { throw readError }
            return value
        }
    }

    func save(_ value: String) throws {
        lock.withLock {
            self.value = value
            saveCount += 1
        }
    }

    func delete() throws {
        try lock.withLock {
            if let deleteError { throw deleteError }
            value = nil
            deleteCount += 1
        }
    }
}

struct CustomHeaderStoreTests {
    @Test func roundTripsThroughJSON() throws {
        let storage = InMemorySecretStorage()
        let store = CustomHeaderStore(storage: storage)
        let headers = [
            CustomHeader(name: "X-Example-Token", value: "fake-token", isEnabled: true),
            CustomHeader(name: "X-Other", value: "fake-other", isEnabled: false),
        ]
        try store.save(headers)
        #expect(storage.storedValue != nil)
        #expect(try store.load() == headers)
    }

    @Test func missingItemLoadsAsEmpty() throws {
        #expect(try CustomHeaderStore(storage: InMemorySecretStorage()).load().isEmpty)
    }

    @Test func emptyListDeletesTheItem() throws {
        let storage = InMemorySecretStorage(value: "[]")
        try CustomHeaderStore(storage: storage).save([])
        #expect(storage.storedValue == nil)
        #expect(storage.deleteCount == 1)
    }

    @Test func corruptDataThrows() {
        let store = CustomHeaderStore(storage: InMemorySecretStorage(value: "not json"))
        #expect(throws: CustomHeaderStoreError.corruptData) { try store.load() }
    }

    @Test func undecodableKeychainDataThrowsCorrupt() {
        let store = CustomHeaderStore(storage: InMemorySecretStorage(readError: KeychainError.invalidData))
        #expect(throws: CustomHeaderStoreError.corruptData) { try store.load() }
    }
}

struct CustomHeadersEditorStateTests {
    private static let corrupt = "not json"
    private let newHeader = CustomHeader(name: "X-Example", value: "fake-value", isEnabled: true)

    @Test func failedLoadDoesNotAllowSaving() {
        let storage = InMemorySecretStorage(value: Self.corrupt)
        let store = CustomHeaderStore(storage: storage)
        var state = CustomHeadersEditorState()
        state.load(from: store)
        state.headers = [newHeader]
        state.save(to: store)

        #expect(state.error == CustomHeaderStoreError.corruptData.errorDescription)
        #expect(!state.canSave)
        #expect(state.canReset)
        #expect(storage.storedValue == Self.corrupt)
    }

    @Test func resetDeletesStoredDataAndAllowsSaving() throws {
        let storage = InMemorySecretStorage(value: Self.corrupt)
        let store = CustomHeaderStore(storage: storage)
        var state = CustomHeadersEditorState()
        state.load(from: store)
        state.reset(using: store)

        #expect(storage.storedValue == nil)
        #expect(state.error == nil)
        #expect(state.canSave)
        #expect(state.headers.isEmpty)

        state.headers = [newHeader]
        state.save(to: store)
        #expect(try store.load() == [newHeader])
    }

    @Test func resetInNormalStateDoesNothing() throws {
        let storage = InMemorySecretStorage()
        let store = CustomHeaderStore(storage: storage)
        try store.save([newHeader])
        var state = CustomHeadersEditorState()
        state.load(from: store)
        let storedBefore = storage.storedValue
        state.reset(using: store)

        #expect(!state.canReset)
        #expect(storage.deleteCount == 0)
        #expect(storage.storedValue == storedBefore)
        #expect(state.headers == [newHeader])
    }

    @Test func loadThenSaveWritesNothing() throws {
        let storage = InMemorySecretStorage()
        let store = CustomHeaderStore(storage: storage)
        try store.save([newHeader])
        let writesBefore = storage.saveCount
        var state = CustomHeadersEditorState()
        state.load(from: store)
        state.save(to: store)

        #expect(storage.saveCount == writesBefore)
        #expect(storage.deleteCount == 0)
    }

    @Test func failedReloadRearmsOverwriteGuard() throws {
        let storage = InMemorySecretStorage()
        let store = CustomHeaderStore(storage: storage)
        try store.save([newHeader])
        let writesBefore = storage.saveCount
        let storedBefore = storage.storedValue
        var state = CustomHeadersEditorState()
        state.load(from: store)
        #expect(state.canSave)

        storage.setReadError(KeychainError.unexpectedStatus(1))
        state.load(from: store)
        state.headers = []
        state.save(to: store)

        #expect(!state.canSave)
        #expect(state.error != nil)
        #expect(storage.saveCount == writesBefore)
        #expect(storage.deleteCount == 0)
        #expect(storage.storedValue == storedBefore)
    }

    @Test func nonCorruptReadFailureOffersNoReset() {
        let storage = InMemorySecretStorage(readError: KeychainError.unexpectedStatus(1))
        var state = CustomHeadersEditorState()
        state.load(from: CustomHeaderStore(storage: storage))

        #expect(state.error != nil)
        #expect(!state.canSave)
        #expect(!state.canReset)
    }

    @Test func corruptReadFailureOffersReset() {
        var state = CustomHeadersEditorState()
        state.load(from: CustomHeaderStore(storage: InMemorySecretStorage(value: Self.corrupt)))

        #expect(state.error != nil)
        #expect(state.canReset)
    }

    @Test func failedDeleteKeepsFailedState() {
        let storage = InMemorySecretStorage(
            value: Self.corrupt,
            deleteError: KeychainError.unexpectedStatus(1)
        )
        let store = CustomHeaderStore(storage: storage)
        var state = CustomHeadersEditorState()
        state.load(from: store)
        state.reset(using: store)

        #expect(state.error != nil)
        #expect(!state.canSave)
        #expect(state.canReset)
        #expect(storage.storedValue == Self.corrupt)
    }
}
