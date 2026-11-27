import Foundation
import Observation

struct ShortcutCapture: Sendable, Equatable {
    enum Outcome: Sendable, Equatable {
        case pending
        case committed(Set<ModifierKey>)
        case cancelled

        func keys(replacing original: Set<ModifierKey>) -> Set<ModifierKey> {
            if case .committed(let keys) = self { return keys }
            return original
        }
    }

    private(set) var collected: Set<ModifierKey> = []
    private(set) var outcome: Outcome = .pending

    init() {}

    // Collects the union of every key held until all are released.
    mutating func modifiersChanged(pressed: Set<ModifierKey>) -> Outcome {
        guard outcome == .pending else { return outcome }
        collected.formUnion(pressed)
        if pressed.isEmpty, !collected.isEmpty {
            outcome = .committed(collected)
        }
        return outcome
    }

    mutating func cancel() -> Outcome {
        guard outcome == .pending else { return outcome }
        outcome = .cancelled
        return outcome
    }
}

@MainActor
@Observable
final class ShortcutCaptureState {
    // The hotkey monitor ignores events while the Settings window records a shortcut.
    private(set) var isCapturing = false
    @ObservationIgnored var onBegin: (@MainActor () -> Void)?

    func begin() {
        guard !isCapturing else { return }
        isCapturing = true
        onBegin?()
    }

    func end() {
        isCapturing = false
    }
}
