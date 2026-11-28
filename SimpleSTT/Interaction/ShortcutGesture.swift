import Foundation

struct ShortcutGesture: Sendable, Equatable {
    static let minimumHold: TimeInterval = 0.3
    // Long enough to tell a dictation hold from a modifier used in another app's shortcut.
    static let activationDelay: TimeInterval = 0.15

    enum Input: Sendable, Equatable {
        case modifiersChanged(pressed: Set<ModifierKey>, at: TimeInterval)
        case otherKeyPressed(isEscape: Bool)
        case activationElapsed(at: TimeInterval)
    }

    enum Action: Sendable, Equatable {
        case start(ShortcutBinding)
        case switched(ShortcutBinding)
        case finish
        case cancel
        case escape
    }

    private enum Phase: Sendable, Equatable {
        // The bindings are snapshotted at the start so a settings change mid-hold cannot strand the gesture.
        case held(active: ShortcutBinding, since: TimeInterval, bindings: [ShortcutBinding])
        case idle
        case pending(active: ShortcutBinding, since: TimeInterval, bindings: [ShortcutBinding])
        case suppressed
    }

    private var phase: Phase = .idle
    private var previousPressed: Set<ModifierKey> = []

    init() {}

    var isHeld: Bool {
        if case .held = phase { return true }
        return false
    }

    var isPending: Bool {
        if case .pending = phase { return true }
        return false
    }

    var activationDeadline: TimeInterval? {
        if case .pending(_, let since, _) = phase { return since + Self.activationDelay }
        return nil
    }

    mutating func handle(_ input: Input, bindings: [ShortcutBinding]) -> Action? {
        switch input {
        case .modifiersChanged(let pressed, let time):
            let previous = previousPressed
            previousPressed = pressed
            return modifiersChanged(pressed: pressed, previous: previous, at: time, bindings: bindings)
        case .otherKeyPressed(let isEscape):
            return otherKeyPressed(isEscape: isEscape)
        case .activationElapsed(let time):
            return activationElapsed(at: time)
        }
    }

    // Records the pressed keys during capture so a later release is never read as a press.
    mutating func suspend(pressed: Set<ModifierKey>) -> Bool {
        let wasHeld = isHeld
        previousPressed = pressed
        phase = pressed.isEmpty ? .idle : .suppressed
        return wasHeld
    }

    // Cancels an in-flight hold when capture starts without key events to read pressed state from.
    mutating func interrupt() -> Bool {
        let wasHeld = isHeld
        guard wasHeld || isPending else { return false }
        phase = .suppressed
        return wasHeld
    }

    private mutating func activationElapsed(at time: TimeInterval) -> Action? {
        // Rejects a stale earlier timer; written as activationDeadline is, so exactly the deadline always passes.
        guard case .pending(let active, let since, let snapshot) = phase,
              time >= since + Self.activationDelay else { return nil }
        phase = .held(active: active, since: since, bindings: snapshot)
        return .start(active)
    }

    private mutating func modifiersChanged(
        pressed: Set<ModifierKey>,
        previous: Set<ModifierKey>,
        at time: TimeInterval,
        bindings: [ShortcutBinding]
    ) -> Action? {
        switch phase {
        case .idle:
            // Reaching an exact match by releasing a key never starts anything.
            let keyWentDown = !pressed.isSubset(of: previous)
            guard keyWentDown, let binding = bindings.firstMatch(for: pressed) else { return nil }
            phase = .pending(active: binding, since: time, bindings: bindings)
            return nil

        case .pending(let active, let since, let snapshot):
            guard active.keys.isSubset(of: pressed) else {
                phase = .idle
                return nil
            }
            guard pressed != active.keys else { return nil }
            if let other = snapshot.firstMatch(for: pressed) {
                phase = .pending(active: other, since: since, bindings: snapshot)
                return nil
            }
            phase = .suppressed
            return nil

        case .held(let active, let since, let snapshot):
            guard active.keys.isSubset(of: pressed) else {
                phase = .idle
                return time - since >= Self.minimumHold ? .finish : .cancel
            }
            guard pressed != active.keys else { return nil }
            if let other = snapshot.firstMatch(for: pressed) {
                phase = .held(active: other, since: since, bindings: snapshot)
                return .switched(other)
            }
            phase = .suppressed
            return .cancel

        case .suppressed:
            if pressed.isEmpty {
                phase = .idle
            }
            return nil
        }
    }

    private mutating func otherKeyPressed(isEscape: Bool) -> Action? {
        switch phase {
        case .held:
            phase = .suppressed
            // Escape must abort in-flight work even when the coordinator is processing.
            return isEscape ? .escape : .cancel
        case .pending:
            phase = .suppressed
            return isEscape ? .escape : nil
        case .idle:
            return isEscape ? .escape : nil
        case .suppressed:
            // Escape must still abort in-flight work while the gesture waits for all keys to be released.
            return isEscape ? .escape : nil
        }
    }
}
