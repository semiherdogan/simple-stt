import AppKit

@MainActor
final class HotkeyMonitor {
    private let trigger: () -> PushToTalkKey
    private let onAction: (PushToTalkGesture.Action) -> Void
    private var gesture = PushToTalkGesture()
    private var latchedTrigger = LatchedTrigger()
    private var flagsMonitors: [Any] = []
    private var keyDownMonitors: [Any] = []

    init(trigger: @escaping () -> PushToTalkKey, onAction: @escaping (PushToTalkGesture.Action) -> Void) {
        self.trigger = trigger
        self.onAction = onAction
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

    private func installMonitors(for mask: NSEvent.EventTypeMask, kind: PushToTalkEventKind) -> [Any] {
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

    private func handle(kind: PushToTalkEventKind, keyCode: Int, flags: UInt64, timestamp: TimeInterval) {
        let activeTrigger = latchedTrigger.resolve(current: trigger(), gestureIsIdle: gesture.isIdle)
        guard let input = PushToTalkDecoder.decode(
            kind: kind,
            keyCode: keyCode,
            flags: flags,
            timestamp: timestamp,
            trigger: activeTrigger
        ),
            let action = gesture.handle(input)
        else { return }
        onAction(action)
    }
}
