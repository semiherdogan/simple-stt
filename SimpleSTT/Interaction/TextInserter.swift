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
    private let restoreEnabled: () -> Bool
    private let sleep: Sleep

    private var pending: PendingRestore?
    private var restoreTask: Task<Void, Never>?

    init(
        pasteboard: NSPasteboard = .general,
        postPaste: @escaping () -> Bool = TextInserter.postPasteShortcut,
        isAccessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        restoreEnabled: @escaping () -> Bool = { SettingsStore.defaultRestoreClipboard },
        sleep: @escaping Sleep = { try? await Task.sleep(for: $0) }
    ) {
        self.pasteboard = pasteboard
        self.postPaste = postPaste
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.restoreEnabled = restoreEnabled
        self.sleep = sleep
    }

    func insert(_ text: String, pasteAllowed: Bool) throws -> RecordingOutcome {
        let willPaste = pasteAllowed && isAccessibilityTrusted()
        let willRestore = willPaste && restoreEnabled()

        // Our previous write still on the clipboard means the earlier snapshot holds the user's real contents.
        let carriedOver = takePendingSnapshot()
        let snapshot = willRestore ? (carriedOver ?? captureSnapshot()) : nil

        try write(text, transient: willRestore)
        let ownChangeCount = pasteboard.changeCount

        guard willPaste else {
            return .copiedToClipboard
        }
        guard postPaste() else {
            // The text is now the user's only copy, so it must not stay marked as transient.
            if willRestore {
                try write(text, transient: false)
            }
            return .copiedToClipboard
        }
        if let snapshot {
            scheduleRestore(PendingRestore(items: snapshot, changeCount: ownChangeCount))
        }
        return .inserted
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
