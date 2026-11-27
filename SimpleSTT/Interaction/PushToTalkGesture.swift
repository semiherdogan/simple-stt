import Foundation

struct PushToTalkGesture: Sendable, Equatable {
    static let minimumHold: TimeInterval = 0.3

    enum Input: Sendable, Equatable {
        case triggerPressed(at: TimeInterval)
        case triggerReleased(at: TimeInterval)
        case otherKeyPressed(isEscape: Bool)
    }

    enum Action: Sendable, Equatable {
        case start
        case finish
        case cancel
        case escape
    }

    private enum Phase: Sendable, Equatable {
        case idle
        case held(since: TimeInterval)
        case suppressed
    }

    private var phase: Phase = .idle

    init() {}

    var isIdle: Bool { phase == .idle }

    mutating func handle(_ input: Input) -> Action? {
        switch (phase, input) {
        case (.idle, .triggerPressed(let time)):
            phase = .held(since: time)
            return .start

        case (.held(let since), .triggerReleased(let time)):
            phase = .idle
            return time - since >= Self.minimumHold ? .finish : .cancel

        case (.held, .otherKeyPressed(let isEscape)):
            phase = .suppressed
            // Escape must abort in-flight work even when the coordinator is processing.
            return isEscape ? .escape : .cancel

        case (.suppressed, .triggerReleased):
            phase = .idle
            return nil

        case (.idle, .otherKeyPressed(let isEscape)):
            return isEscape ? .escape : nil

        default:
            return nil
        }
    }
}
