import Foundation
import Testing
@testable import SimpleSTT

struct PushToTalkGestureTests {
    private static let origin: TimeInterval = 0
    private static let minimum = PushToTalkGesture.minimumHold

    private func held() -> PushToTalkGesture {
        var gesture = PushToTalkGesture()
        _ = gesture.handle(.triggerPressed(at: Self.origin))
        return gesture
    }

    private func suppressed() -> PushToTalkGesture {
        var gesture = held()
        _ = gesture.handle(.otherKeyPressed(isEscape: false))
        return gesture
    }

    @Test func minimumHoldIsThreeTenths() {
        #expect(PushToTalkGesture.minimumHold == 0.3)
    }

    @Test func idlePressStarts() {
        var gesture = PushToTalkGesture()
        #expect(gesture.handle(.triggerPressed(at: Self.origin)) == .start)
    }

    @Test func heldReleaseAfterMinimumFinishes() {
        var gesture = held()
        #expect(gesture.handle(.triggerReleased(at: Self.origin + 1)) == .finish)
    }

    @Test func heldReleaseAtExactBoundaryFinishes() {
        var gesture = held()
        #expect(gesture.handle(.triggerReleased(at: Self.origin + Self.minimum)) == .finish)
    }

    @Test func heldReleaseJustBelowBoundaryCancels() {
        var gesture = held()
        #expect(gesture.handle(.triggerReleased(at: Self.origin + Self.minimum - 0.001)) == .cancel)
    }

    @Test func releaseReturnsToIdle() {
        var gesture = held()
        _ = gesture.handle(.triggerReleased(at: Self.origin + 1))
        #expect(gesture.handle(.triggerPressed(at: Self.origin + 2)) == .start)
    }

    @Test(arguments: [(true, PushToTalkGesture.Action.escape), (false, PushToTalkGesture.Action.cancel)])
    func heldOtherKeyEmitsActionAndSuppresses(isEscape: Bool, expected: PushToTalkGesture.Action) {
        var gesture = held()
        #expect(gesture.handle(.otherKeyPressed(isEscape: isEscape)) == expected)
        #expect(gesture.handle(.triggerReleased(at: Self.origin + 1)) == nil)
    }

    @Test func suppressedReleaseGoesIdleWithoutAction() {
        var gesture = suppressed()
        #expect(gesture.handle(.triggerReleased(at: Self.origin + 1)) == nil)
        #expect(gesture.handle(.triggerPressed(at: Self.origin + 2)) == .start)
    }

    @Test func suppressedIgnoresEverythingElse() {
        var gesture = suppressed()
        #expect(gesture.handle(.triggerPressed(at: Self.origin + 1)) == nil)
        #expect(gesture.handle(.otherKeyPressed(isEscape: false)) == nil)
        #expect(gesture.handle(.otherKeyPressed(isEscape: true)) == nil)
    }

    @Test func heldPressAgainIsIgnored() {
        var gesture = held()
        #expect(gesture.handle(.triggerPressed(at: Self.origin + 0.1)) == nil)
        // Original press time still counts for the hold duration.
        #expect(gesture.handle(.triggerReleased(at: Self.origin + Self.minimum)) == .finish)
    }

    @Test func idleEscapeEmitsEscape() {
        var gesture = PushToTalkGesture()
        #expect(gesture.handle(.otherKeyPressed(isEscape: true)) == .escape)
    }

    @Test func idleNonEscapeKeyIgnored() {
        var gesture = PushToTalkGesture()
        #expect(gesture.handle(.otherKeyPressed(isEscape: false)) == nil)
    }

    @Test func idleReleaseIgnored() {
        var gesture = PushToTalkGesture()
        #expect(gesture.handle(.triggerReleased(at: Self.origin)) == nil)
    }
}
