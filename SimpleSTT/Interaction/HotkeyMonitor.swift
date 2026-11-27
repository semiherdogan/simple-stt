import AppKit
import Carbon.HIToolbox

@MainActor
final class HotkeyMonitor {
    private enum EventKind {
        case flagsChanged
        case keyDown
    }

    private static let escapeKeyCode = Int(kVK_Escape)

    private let bindings: () -> [ShortcutBinding]
    private let captureState: ShortcutCaptureState
    private let onAction: (ShortcutGesture.Action) -> Void
    private var gesture = ShortcutGesture()
    private var flagsMonitors: [Any] = []
    private var keyDownMonitors: [Any] = []

    init(
        bindings: @escaping () -> [ShortcutBinding],
        captureState: ShortcutCaptureState,
        onAction: @escaping (ShortcutGesture.Action) -> Void
    ) {
        self.bindings = bindings
        self.captureState = captureState
        self.onAction = onAction
        captureState.onBegin = { [weak self] in
            guard let self, self.gesture.interrupt() else { return }
            self.onAction(.cancel)
        }
    }

    var isStarted: Bool { !flagsMonitors.isEmpty }

    func start() {
        guard flagsMonitors.isEmpty else { return }
        flagsMonitors = installMonitors(for: .flagsChanged, kind: .flagsChanged)
    }

    // keyDown is observed only during a dictation so ordinary typing is never seen while idle.
    func setKeyDownObservation(_ enabled: Bool) {
        if enabled {
            guard isStarted, keyDownMonitors.isEmpty else { return }
            keyDownMonitors = installMonitors(for: .keyDown, kind: .keyDown)
        } else {
            keyDownMonitors.forEach(NSEvent.removeMonitor)
            keyDownMonitors = []
        }
    }

    private func installMonitors(for mask: NSEvent.EventTypeMask, kind: EventKind) -> [Any] {
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let keyCode = Int(event.keyCode)
            let flags = UInt64(event.modifierFlags.rawValue)
            let timestamp = event.timestamp
            MainActor.assumeIsolated {
                self?.handle(kind: kind, keyCode: keyCode, flags: flags, timestamp: timestamp)
            }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let keyCode = Int(event.keyCode)
            let flags = UInt64(event.modifierFlags.rawValue)
            let timestamp = event.timestamp
            MainActor.assumeIsolated {
                self?.handle(kind: kind, keyCode: keyCode, flags: flags, timestamp: timestamp)
            }
            return event
        }
        return [global, local].compactMap { $0 }
    }

    private func handle(kind: EventKind, keyCode: Int, flags: UInt64, timestamp: TimeInterval) {
        if captureState.isCapturing {
            guard kind == .flagsChanged else { return }
            if gesture.suspend(pressed: ModifierKey.pressed(inFlags: flags)) {
                onAction(.cancel)
            }
            return
        }
        let input: ShortcutGesture.Input
        switch kind {
        case .flagsChanged:
            // Derived from the full flags, not the key code, so a missed event cannot leave a stale key.
            input = .modifiersChanged(pressed: ModifierKey.pressed(inFlags: flags), at: timestamp)
        case .keyDown:
            input = .otherKeyPressed(isEscape: keyCode == Self.escapeKeyCode)
        }
        guard let action = gesture.handle(input, bindings: bindings()) else { return }
        onAction(action)
    }
}
