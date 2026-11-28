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
    private var activationTask: Task<Void, Never>?
    private var activationGeneration = Int.zero
    private var isDictationInFlight = false

    init(
        bindings: @escaping () -> [ShortcutBinding],
        captureState: ShortcutCaptureState,
        onAction: @escaping (ShortcutGesture.Action) -> Void
    ) {
        self.bindings = bindings
        self.captureState = captureState
        self.onAction = onAction
        captureState.onBegin = { [weak self] in
            guard let self else { return }
            let interrupted = self.updatingGesture { self.gesture.interrupt() }
            if interrupted {
                self.onAction(.cancel)
            }
        }
    }

    var isStarted: Bool { !flagsMonitors.isEmpty }

    func start() {
        guard flagsMonitors.isEmpty else { return }
        flagsMonitors = installMonitors(for: .flagsChanged, kind: .flagsChanged)
        updateKeyDownMonitors()
    }

    func setKeyDownObservation(_ enabled: Bool) {
        isDictationInFlight = enabled
        updateKeyDownMonitors()
    }

    // keyDown is observed only while a shortcut key is held or a dictation runs, so ordinary typing is never seen.
    private func updateKeyDownMonitors() {
        if isStarted && (isDictationInFlight || gesture.isPending || gesture.isHeld) {
            guard keyDownMonitors.isEmpty else { return }
            keyDownMonitors = installMonitors(for: .keyDown, kind: .keyDown)
        } else {
            keyDownMonitors.forEach(NSEvent.removeMonitor)
            keyDownMonitors = []
        }
    }

    // Every gesture change passes here: the timer follows pending, key-down observation follows pending, held and dictation.
    private func updatingGesture<Result>(_ change: () -> Result) -> Result {
        let wasPending = gesture.isPending
        let result = change()
        let isPending = gesture.isPending
        if !wasPending && isPending {
            scheduleActivation()
        } else if wasPending && !isPending {
            activationTask?.cancel()
            activationTask = nil
        }
        updateKeyDownMonitors()
        return result
    }

    private func scheduleActivation() {
        activationTask?.cancel()
        activationTask = nil
        guard let deadline = gesture.activationDeadline else { return }
        activationGeneration += 1
        let generation = activationGeneration
        activationTask = Task { [weak self] in
            let remaining = max(.zero, deadline - ProcessInfo.processInfo.systemUptime)
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            self?.activationElapsed(deadline: deadline, generation: generation)
        }
    }

    private func activationElapsed(deadline: TimeInterval, generation: Int) {
        if generation == activationGeneration {
            activationTask = nil
        }
        // Clamped to the deadline, which the gesture checks with the same expression, so a lagging clock never reads as early.
        let time = max(ProcessInfo.processInfo.systemUptime, deadline)
        let input = ShortcutGesture.Input.activationElapsed(at: time)
        guard let action = updatingGesture({ gesture.handle(input, bindings: bindings()) }) else { return }
        onAction(action)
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
            let pressed = ModifierKey.pressed(inFlags: flags)
            if updatingGesture({ gesture.suspend(pressed: pressed) }) {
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
        let currentBindings = bindings()
        guard let action = updatingGesture({ gesture.handle(input, bindings: currentBindings) }) else { return }
        onAction(action)
    }
}
