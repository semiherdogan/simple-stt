import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum TextInsertionError: LocalizedError {
    case clipboardWriteFailed

    var errorDescription: String? {
        switch self {
        case .clipboardWriteFailed:
            "The transcription could not be copied to the clipboard."
        }
    }
}

@MainActor
final class TextInserter: TextInserting {
    typealias Sleep = @Sendable (Duration) async -> Void

    nonisolated static let pasteKeyCode = CGKeyCode(kVK_ANSI_V)
    static let restoreDelay: Duration = .milliseconds(500)
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private struct SnapshotEntry {
        let type: NSPasteboard.PasteboardType
        let data: Data
    }

    private struct PendingRestore {
        let items: [[SnapshotEntry]]
        let changeCount: Int
    }

    private let pasteboard: NSPasteboard
    private let postPaste: () -> Bool
    private let isAccessibilityTrusted: () -> Bool
    private let sleep: Sleep

    private var pending: PendingRestore?
    private var restoreTask: Task<Void, Never>?

    init(
        pasteboard: NSPasteboard = .general,
        postPaste: @escaping () -> Bool = TextInserter.postPasteShortcut,
        isAccessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        sleep: @escaping Sleep = { try? await Task.sleep(for: $0) }
    ) {
        self.pasteboard = pasteboard
        self.postPaste = postPaste
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.sleep = sleep
    }

    func insert(_ text: String, pasteAllowed: Bool) throws -> RecordingOutcome {
        let willPaste = pasteAllowed && isAccessibilityTrusted()

        // Our previous write still on the clipboard means the earlier snapshot holds the user's real contents.
        let carriedOver = takePendingSnapshot()

        guard willPaste else {
            try write(text, transient: false)
            return .copiedToClipboard
        }

        let snapshot = carriedOver ?? captureSnapshot()
        try write(text, transient: true)
        let ownChangeCount = pasteboard.changeCount

        guard postPaste() else {
            // The text is now the user's only copy, so it must not stay marked as transient.
            try write(text, transient: false)
            return .copiedToClipboard
        }
        scheduleRestore(PendingRestore(items: snapshot, changeCount: ownChangeCount))
        return .inserted
    }

    func copyToClipboard(_ text: String) throws {
        // The user chose this text, so no earlier restore may overwrite it.
        _ = takePendingSnapshot()
        try write(text, transient: false)
    }

    private func write(_ text: String, transient: Bool) throws {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if transient {
            item.setData(Data(), forType: Self.transientType)
        }
        guard pasteboard.writeObjects([item]) else {
            throw TextInsertionError.clipboardWriteFailed
        }
    }

    private func takePendingSnapshot() -> [[SnapshotEntry]]? {
        restoreTask?.cancel()
        restoreTask = nil
        defer { pending = nil }
        guard let pending, pending.changeCount == pasteboard.changeCount else { return nil }
        return pending.items
    }

    private func captureSnapshot() -> [[SnapshotEntry]] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            let entries = item.types.compactMap { type in
                item.data(forType: type).map { SnapshotEntry(type: type, data: $0) }
            }
            return entries.isEmpty ? nil : entries
        }
    }

    private func scheduleRestore(_ restore: PendingRestore) {
        pending = restore
        let sleep = sleep
        restoreTask = Task { [weak self] in
            await sleep(Self.restoreDelay)
            guard !Task.isCancelled, let self else { return }
            self.performRestore()
        }
    }

    private func performRestore() {
        defer {
            pending = nil
            restoreTask = nil
        }
        guard let pending, pending.changeCount == pasteboard.changeCount else { return }
        pasteboard.clearContents()
        let items = pending.items.map { entries in
            let item = NSPasteboardItem()
            entries.forEach { item.setData($0.data, forType: $0.type) }
            return item
        }
        guard !items.isEmpty else { return }
        pasteboard.writeObjects(items)
    }

    private nonisolated static func postPasteShortcut() -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: pasteKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: pasteKeyCode, keyDown: false)
        else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }
}
