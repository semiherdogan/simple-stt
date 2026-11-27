import Foundation

struct ShortcutGesture: Sendable, Equatable {
    static let minimumHold: TimeInterval = 0.3

    enum Input: Sendable, Equatable {
        case modifiersChanged(pressed: Set<ModifierKey>, at: TimeInterval)
        case otherKeyPressed(isEscape: Bool)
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
        case suppressed
    }

    private var phase: Phase = .idle
    private var previousPressed: Set<ModifierKey> = []

    init() {}

    var isHeld: Bool {
        if case .held = phase { return true }
        return false
    }

    mutating func handle(_ input: Input, bindings: [ShortcutBinding]) -> Action? {
        switch input {
        case .modifiersChanged(let pressed, let time):
            let previous = previousPressed
            previousPressed = pressed
            return modifiersChanged(pressed: pressed, previous: previous, at: time, bindings: bindings)
        case .otherKeyPressed(let isEscape):
            return otherKeyPressed(isEscape: isEscape)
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
        guard isHeld else { return false }
        phase = .suppressed
        return true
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
            phase = .held(active: binding, since: time, bindings: bindings)
            return .start(binding)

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
        case .idle:
            return isEscape ? .escape : nil
        case .suppressed:
            return nil
        }
    }
}
