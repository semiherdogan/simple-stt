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
    static let pasteKeyCode = CGKeyCode(kVK_ANSI_V)

    func insert(_ text: String, pasteAllowed: Bool) throws -> RecordingOutcome {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            throw TextInsertionError.clipboardWriteFailed
        }
        guard pasteAllowed, AXIsProcessTrusted(), postPasteShortcut() else {
            return .copiedToClipboard
        }
        return .inserted
    }

    private func postPasteShortcut() -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: Self.pasteKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: Self.pasteKeyCode, keyDown: false)
        else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }
}
