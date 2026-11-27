import Testing
@testable import SimpleSTT

struct ShortcutCaptureTests {
    private static let original: Set<ModifierKey> = [.rightCommand]

    @Test func commitsUnionOfKeysWhenAllReleased() {
        var capture = ShortcutCapture()
        #expect(capture.modifiersChanged(pressed: [.rightOption]) == .pending)
        #expect(capture.modifiersChanged(pressed: [.rightOption, .leftShift]) == .pending)
        #expect(capture.modifiersChanged(pressed: [.leftShift]) == .pending)
        #expect(capture.modifiersChanged(pressed: [.leftShift, .function]) == .pending)
        let outcome = capture.modifiersChanged(pressed: [])
        #expect(outcome == .committed([.rightOption, .leftShift, .function]))
        #expect(outcome.keys(replacing: Self.original) == [.rightOption, .leftShift, .function])
    }

    @Test func releaseBeforeAnyPressStaysPending() {
        var capture = ShortcutCapture()
        #expect(capture.modifiersChanged(pressed: []) == .pending)
    }

    @Test func cancelKeepsOriginalKeys() {
        var capture = ShortcutCapture()
        _ = capture.modifiersChanged(pressed: [.rightOption])
        let outcome = capture.cancel()
        #expect(outcome == .cancelled)
        #expect(outcome.keys(replacing: Self.original) == Self.original)
    }

    @Test func pendingKeepsOriginalKeys() {
        #expect(ShortcutCapture.Outcome.pending.keys(replacing: Self.original) == Self.original)
    }

    @Test func finishedCaptureIgnoresLaterInput() {
        var capture = ShortcutCapture()
        _ = capture.modifiersChanged(pressed: [.rightOption])
        _ = capture.cancel()
        #expect(capture.modifiersChanged(pressed: [.leftShift]) == .cancelled)
        #expect(capture.modifiersChanged(pressed: []) == .cancelled)

        var committed = ShortcutCapture()
        _ = committed.modifiersChanged(pressed: [.rightOption])
        _ = committed.modifiersChanged(pressed: [])
        #expect(committed.cancel() == .committed([.rightOption]))
    }

    @Test func duplicateRowsAreFlaggedAfterTheFirst() {
        let first = ShortcutBinding(keys: [.rightCommand])
        let second = ShortcutBinding(keys: [.rightOption])
        let duplicate = ShortcutBinding(keys: [.rightCommand])
        let empty = ShortcutBinding()
        let otherEmpty = ShortcutBinding()
        let ids = ShortcutsSection.duplicateIDs(in: [first, second, duplicate, empty, otherEmpty])
        #expect(ids == [duplicate.id])
    }

    @Test func singleRowCannotBeDeleted() {
        let only = ShortcutBinding(keys: [.rightCommand])
        #expect(!ShortcutsSection.canDelete(only.id, in: [only]))
    }

    @Test func lastUsableRowCannotBeDeletedEvenWithEmptyRows() {
        let usable = ShortcutBinding(keys: [.rightCommand])
        let empty = ShortcutBinding()
        let bindings = [usable, empty]
        #expect(!ShortcutsSection.canDelete(usable.id, in: bindings))
        #expect(ShortcutsSection.canDelete(empty.id, in: bindings))
    }

    @Test func eitherRowCanBeDeletedWhenMultipleUsableRowsExist() {
        let first = ShortcutBinding(keys: [.rightCommand])
        let second = ShortcutBinding(keys: [.rightOption])
        let bindings = [first, second]
        #expect(ShortcutsSection.canDelete(first.id, in: bindings))
        #expect(ShortcutsSection.canDelete(second.id, in: bindings))
    }

    @Test @MainActor func captureStateBeginAndEndTransitionCorrectly() {
        let state = ShortcutCaptureState()
        var beginCount = 0
        state.onBegin = { beginCount += 1 }

        state.begin()
        #expect(state.isCapturing)
        #expect(beginCount == 1)

        state.begin()
        #expect(state.isCapturing)
        #expect(beginCount == 1)

        state.end()
        #expect(!state.isCapturing)
        state.end()
        #expect(!state.isCapturing)

        state.begin()
        #expect(state.isCapturing)
        #expect(beginCount == 2)
    }
}
