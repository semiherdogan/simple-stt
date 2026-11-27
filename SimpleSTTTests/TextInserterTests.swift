import AppKit
import Foundation
import Testing
@testable import SimpleSTT

@MainActor
private final class ManualSleeper {
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var pendingCount: Int { waiters.count }

    func sleep() async {
        await withCheckedContinuation { waiters.append($0) }
    }

    func fire() {
        let current = waiters
        waiters = []
        current.forEach { $0.resume() }
    }
}

@MainActor
struct TextInserterTests {
    private static let transcript = "transcribed text"
    private static let secondTranscript = "second transcribed text"
    private static let originalText = "original text"
    private static let originalHTML = "<b>original</b>"
    private static let foreignText = "copied by someone else"
    private static let customType = NSPasteboard.PasteboardType("com.simplestt.tests.custom")
    private static let customData = Data([9, 8, 7])
    private static let maxYields = 1_000
    private static let waitTimeout: Duration = .seconds(5)

    private let pasteboard = NSPasteboard.withUniqueName()
    private let sleeper = ManualSleeper()
    private let pasteCount = Box()

    private final class Box {
        var value = 0
    }

    private func makeInserter(
        trusted: Bool = true,
        pasteSucceeds: Bool = true
    ) -> TextInserter {
        let sleeper = sleeper
        let counter = pasteCount
        return TextInserter(
            pasteboard: pasteboard,
            postPaste: { counter.value += 1; return pasteSucceeds },
            isAccessibilityTrusted: { trusted },
            sleep: { _ in await sleeper.sleep() }
        )
    }

    private func seedMultiTypeClipboard() {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(Self.originalText, forType: .string)
        item.setString(Self.originalHTML, forType: .html)
        item.setData(Self.customData, forType: Self.customType)
        pasteboard.writeObjects([item])
    }

    private func waitUntilRestorePending(waiters: Int = 1) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.waitTimeout)
        while clock.now < deadline {
            if sleeper.pendingCount >= waiters { return }
            await Task.yield()
        }
        Issue.record("Restore was not scheduled in time")
    }

    private func settle() async {
        for _ in 0..<Self.maxYields { await Task.yield() }
    }

    @Test func restoresMultiTypeItemAfterDelay() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()

        let outcome = try inserter.insert(Self.transcript, pasteAllowed: true)
        #expect(outcome == .inserted)
        #expect(pasteboard.string(forType: .string) == Self.transcript)

        await waitUntilRestorePending()
        sleeper.fire()
        await settle()

        let item = try #require(pasteboard.pasteboardItems?.first)
        #expect(pasteboard.pasteboardItems?.count == 1)
        #expect(item.string(forType: .string) == Self.originalText)
        #expect(item.string(forType: .html) == Self.originalHTML)
        #expect(item.data(forType: Self.customType) == Self.customData)
        #expect(item.data(forType: TextInserter.transientType) == nil)
    }

    @Test func foreignChangeBlocksRestore() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()
        _ = try inserter.insert(Self.transcript, pasteAllowed: true)
        await waitUntilRestorePending()

        pasteboard.clearContents()
        pasteboard.setString(Self.foreignText, forType: .string)
        sleeper.fire()
        await settle()

        #expect(pasteboard.string(forType: .string) == Self.foreignText)
    }

    @Test func pasteNotAllowedKeepsTranscription() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()

        let outcome = try inserter.insert(Self.transcript, pasteAllowed: false)
        await settle()

        #expect(outcome == .copiedToClipboard)
        #expect(sleeper.pendingCount == 0)
        #expect(pasteCount.value == 0)
        #expect(pasteboard.string(forType: .string) == Self.transcript)
        #expect(pasteboard.types?.contains(TextInserter.transientType) == false)
    }

    @Test func untrustedProcessKeepsTranscription() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter(trusted: false)

        let outcome = try inserter.insert(Self.transcript, pasteAllowed: true)
        await settle()

        #expect(outcome == .copiedToClipboard)
        #expect(sleeper.pendingCount == 0)
        #expect(pasteCount.value == 0)
        #expect(pasteboard.string(forType: .string) == Self.transcript)
        #expect(pasteboard.types?.contains(TextInserter.transientType) == false)
    }

    @Test func failedPasteLeavesPlainTranscriptionAndNoRestore() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter(pasteSucceeds: false)

        let outcome = try inserter.insert(Self.transcript, pasteAllowed: true)
        await settle()
        sleeper.fire()
        await settle()

        #expect(outcome == .copiedToClipboard)
        #expect(pasteCount.value == 1)
        #expect(pasteboard.string(forType: .string) == Self.transcript)
        #expect(pasteboard.string(forType: .string) != Self.originalText)
        #expect(pasteboard.string(forType: .html) == nil)
        #expect(pasteboard.data(forType: Self.customType) == nil)
        #expect(pasteboard.types?.contains(TextInserter.transientType) == false)
    }

    @Test func transientMarkerIsPresentWhileTranscriptionIsOnClipboard() throws {
        defer { pasteboard.releaseGlobally() }
        let inserter = makeInserter()

        _ = try inserter.insert(Self.transcript, pasteAllowed: true)

        #expect(pasteboard.types?.contains(TextInserter.transientType) == true)
        #expect(pasteboard.string(forType: .string) == Self.transcript)
    }

    @Test func secondInsertRestoresOriginalNotFirstTranscription() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()

        _ = try inserter.insert(Self.transcript, pasteAllowed: true)
        await waitUntilRestorePending()
        _ = try inserter.insert(Self.secondTranscript, pasteAllowed: true)
        #expect(pasteboard.string(forType: .string) == Self.secondTranscript)

        // The cancelled first restore leaves its sleep waiter behind, so the second makes two.
        await waitUntilRestorePending(waiters: 2)
        sleeper.fire()
        await settle()

        let item = try #require(pasteboard.pasteboardItems?.first)
        #expect(item.string(forType: .string) == Self.originalText)
        #expect(item.data(forType: Self.customType) == Self.customData)
    }

    @Test func originallyEmptyClipboardEndsEmpty() async throws {
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        let inserter = makeInserter()

        _ = try inserter.insert(Self.transcript, pasteAllowed: true)
        await waitUntilRestorePending()
        sleeper.fire()
        await settle()

        #expect(pasteboard.pasteboardItems?.isEmpty ?? true)
    }

    @Test func copyToClipboardWritesPlainStringWithoutMarker() throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()

        try inserter.copyToClipboard(Self.transcript)

        #expect(pasteboard.string(forType: .string) == Self.transcript)
        #expect(pasteboard.types?.contains(TextInserter.transientType) == false)
    }

    @Test func copyToClipboardCancelsPendingRestore() async throws {
        defer { pasteboard.releaseGlobally() }
        seedMultiTypeClipboard()
        let inserter = makeInserter()
        _ = try inserter.insert(Self.transcript, pasteAllowed: true)
        await waitUntilRestorePending()

        try inserter.copyToClipboard(Self.secondTranscript)
        sleeper.fire()
        await settle()

        #expect(pasteboard.string(forType: .string) == Self.secondTranscript)
        #expect(pasteboard.string(forType: .html) == nil)
        #expect(pasteboard.types?.contains(TextInserter.transientType) == false)
    }
}
