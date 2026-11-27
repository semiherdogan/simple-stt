import Foundation
import Testing
@testable import SimpleSTT

struct ShortcutGestureTests {
    private static let origin: TimeInterval = 0
    private static let minimum = ShortcutGesture.minimumHold
    private static let late = origin + 1
    private static let command = ShortcutBinding(keys: [.rightCommand], language: "en_US")
    private static let commandShift = ShortcutBinding(keys: [.rightCommand, .rightShift], language: "tr_TR")
    private static let option = ShortcutBinding(keys: [.rightOption])
    private static let bindings = [command, commandShift, option]

    private static func change(_ pressed: Set<ModifierKey>, at time: TimeInterval = origin) -> ShortcutGesture.Input {
        .modifiersChanged(pressed: pressed, at: time)
    }

    private func held(_ binding: ShortcutBinding = command) -> ShortcutGesture {
        var gesture = ShortcutGesture()
        _ = gesture.handle(Self.change(binding.keys), bindings: Self.bindings)
        return gesture
    }

    private func suppressed() -> ShortcutGesture {
        var gesture = held()
        _ = gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings)
        return gesture
    }

    @Test func minimumHoldIsThreeTenths() {
        #expect(ShortcutGesture.minimumHold == 0.3)
    }

    @Test func exactMatchPressStarts() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func multiKeyBindingStartsWhenLastKeyGoesDown() {
        let bindings = [Self.commandShift]
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightShift]), bindings: bindings) == nil)
        #expect(gesture.handle(Self.change([.rightShift, .rightCommand]), bindings: bindings) == .start(Self.commandShift))
    }

    @Test func supersetThatIsNotABindingDoesNotStart() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightCommand, .leftShift]), bindings: Self.bindings) == nil)
    }

    @Test func releasingIntoAMatchDoesNotStart() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightCommand, .leftShift]), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: Self.bindings) == nil)
    }

    @Test func heldReleaseAfterMinimumFinishes() {
        var gesture = held()
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == .finish)
    }

    @Test func heldReleaseAtExactBoundaryFinishes() {
        var gesture = held()
        #expect(gesture.handle(Self.change([], at: Self.origin + Self.minimum), bindings: Self.bindings) == .finish)
    }

    @Test func heldReleaseJustBelowBoundaryCancels() {
        var gesture = held()
        let time = Self.origin + Self.minimum - 0.001
        #expect(gesture.handle(Self.change([], at: time), bindings: Self.bindings) == .cancel)
    }

    @Test func releasingOneKeyOfActiveBindingEnds() {
        var gesture = held(Self.commandShift)
        #expect(gesture.handle(Self.change([.rightShift], at: Self.late), bindings: Self.bindings) == .finish)
    }

    @Test func releaseReturnsToIdle() {
        var gesture = held()
        _ = gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late + 1), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func unchangedPressedSetDoesNothing() {
        var gesture = held()
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.isHeld)
    }

    @Test func switchToSupersetBindingKeepsStartTime() {
        var gesture = held()
        let switchTime = Self.origin + 0.1
        #expect(gesture.handle(Self.change(Self.commandShift.keys, at: switchTime), bindings: Self.bindings) == .switched(Self.commandShift))
        // Measured from the original start, not from the switch.
        let finishTime = Self.origin + Self.minimum
        #expect(gesture.handle(Self.change([], at: finishTime), bindings: Self.bindings) == .finish)
    }

    @Test func releasingExtraKeyOfSwitchedBindingFinishes() {
        var gesture = held()
        _ = gesture.handle(Self.change(Self.commandShift.keys), bindings: Self.bindings)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == .finish)
        #expect(!gesture.isHeld)
    }

    @Test func nonBindingSupersetCancelsAndSuppressesUntilAllKeysUp() {
        var gesture = held()
        #expect(gesture.handle(Self.change([.rightCommand, .leftShift]), bindings: Self.bindings) == .cancel)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand, .rightShift], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == .start(Self.command))
    }

    @Test(arguments: [(true, ShortcutGesture.Action.escape), (false, ShortcutGesture.Action.cancel)])
    func heldOtherKeyEmitsActionAndSuppresses(isEscape: Bool, expected: ShortcutGesture.Action) {
        var gesture = held()
        #expect(gesture.handle(.otherKeyPressed(isEscape: isEscape), bindings: Self.bindings) == expected)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
    }

    @Test func suppressedIgnoresEverythingUntilEmpty() {
        var gesture = suppressed()
        #expect(gesture.handle(Self.change(Self.commandShift.keys), bindings: Self.bindings) == nil)
        #expect(gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings) == nil)
        #expect(gesture.handle(.otherKeyPressed(isEscape: true), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([]), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightOption]), bindings: Self.bindings) == .start(Self.option))
    }

    @Test func idleEscapeEmitsEscape() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(.otherKeyPressed(isEscape: true), bindings: Self.bindings) == .escape)
    }

    @Test func idleNonEscapeKeyIgnored() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings) == nil)
    }

    @Test func idleReleaseIgnored() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([]), bindings: Self.bindings) == nil)
    }

    @Test func bindingsAreSnapshottedDuringHold() {
        var gesture = held()
        // A settings change mid-hold neither strands the gesture nor enables new switches.
        let replaced = [Self.option]
        #expect(gesture.handle(Self.change(Self.commandShift.keys), bindings: replaced) == .switched(Self.commandShift))
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: replaced) == .finish)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: replaced) == nil)
    }

    @Test func newBindingsApplyAfterIdle() {
        var gesture = held()
        _ = gesture.handle(Self.change([], at: Self.late), bindings: [])
        #expect(gesture.handle(Self.change([.rightOption], at: Self.late), bindings: [Self.option]) == .start(Self.option))
    }

    @Test func emptyBindingNeverMatches() {
        var gesture = ShortcutGesture()
        let bindings = [ShortcutBinding()]
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: bindings) == nil)
        #expect(gesture.handle(Self.change([]), bindings: bindings) == nil)
    }

    @Test func duplicateBindingFirstWins() {
        let first = ShortcutBinding(keys: [.rightCommand], language: "de_DE")
        let second = ShortcutBinding(keys: [.rightCommand], language: "fr_FR")
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: [first, second]) == .start(first))
    }

    @Test func suspendWhileHeldReturnsTrueAndLaterReleaseDoesNotFinishOrStart() {
        var gesture = held()
        let wasHeld = gesture.suspend(pressed: [.rightCommand])
        #expect(wasHeld)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
    }

    @Test func keysHeldWhenSuspensionEndsDoNotStartOnPartialRelease() {
        var gesture = ShortcutGesture()
        let wasHeld = gesture.suspend(pressed: [.rightCommand, .leftShift])
        #expect(!wasHeld)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
    }

    @Test func freshPressStartsNormallyAfterAllSuspendedKeysReleased() {
        var gesture = ShortcutGesture()
        let wasHeld = gesture.suspend(pressed: [.rightCommand, .leftShift])
        #expect(!wasHeld)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func suspendWithNoKeysPressedLeavesGestureIdle() {
        var idle = ShortcutGesture()
        let idleWasHeld = idle.suspend(pressed: [])
        #expect(!idleWasHeld)
        #expect(idle.handle(Self.change([.rightCommand]), bindings: Self.bindings) == .start(Self.command))

        var heldGesture = held()
        let heldWasHeld = heldGesture.suspend(pressed: [])
        #expect(heldWasHeld)
        #expect(!heldGesture.isHeld)
        #expect(heldGesture.handle(Self.change([.rightOption], at: Self.late), bindings: Self.bindings) == .start(Self.option))
    }

    @Test func interruptWhileHeldSuppressesUntilAllKeysUp() {
        var gesture = held()
        let interrupted = gesture.interrupt()
        #expect(interrupted)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func interruptWhileIdleReturnsFalseAndStartsNormally() {
        var gesture = ShortcutGesture()
        let interrupted = gesture.interrupt()
        #expect(!interrupted)
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func interruptWhileSuppressedReturnsFalse() {
        var gesture = suppressed()
        let interrupted = gesture.interrupt()
        #expect(!interrupted)
    }
}
