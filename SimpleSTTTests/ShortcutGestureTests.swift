import Foundation
import Testing
@testable import SimpleSTT

struct ShortcutGestureTests {
    private static let origin: TimeInterval = 0
    private static let minimum = ShortcutGesture.minimumHold
    private static let delay = ShortcutGesture.activationDelay
    private static let early = delay / 2
    private static let late = origin + 1
    private static let shortHoldMargin: TimeInterval = 0.01
    private static let command = ShortcutBinding(keys: [.rightCommand], language: "en_US")
    private static let commandShift = ShortcutBinding(keys: [.rightCommand, .rightShift], language: "tr_TR")
    private static let option = ShortcutBinding(keys: [.rightOption])
    private static let bindings = [command, commandShift, option]

    private static func change(_ pressed: Set<ModifierKey>, at time: TimeInterval = origin) -> ShortcutGesture.Input {
        .modifiersChanged(pressed: pressed, at: time)
    }

    private static func activation(at time: TimeInterval = origin + delay) -> ShortcutGesture.Input {
        .activationElapsed(at: time)
    }

    private func pending(_ binding: ShortcutBinding = command) -> ShortcutGesture {
        var gesture = ShortcutGesture()
        _ = gesture.handle(Self.change(binding.keys), bindings: Self.bindings)
        return gesture
    }

    private func held(_ binding: ShortcutBinding = command) -> ShortcutGesture {
        var gesture = pending(binding)
        _ = gesture.handle(Self.activation(), bindings: Self.bindings)
        return gesture
    }

    // Presses at the given time and lets the activation delay elapse.
    private func pressAndActivate(
        _ gesture: inout ShortcutGesture,
        _ keys: Set<ModifierKey>,
        at time: TimeInterval = origin,
        bindings: [ShortcutBinding] = bindings
    ) -> ShortcutGesture.Action? {
        let press = gesture.handle(Self.change(keys, at: time), bindings: bindings)
        guard press == nil, let deadline = gesture.activationDeadline else { return press }
        return gesture.handle(Self.activation(at: deadline), bindings: bindings)
    }

    private func suppressed() -> ShortcutGesture {
        var gesture = held()
        _ = gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings)
        return gesture
    }

    @Test func minimumHoldIsThreeTenths() {
        #expect(ShortcutGesture.minimumHold == 0.3)
    }

    @Test func activationDelayIsFifteenHundredths() {
        #expect(ShortcutGesture.activationDelay == 0.15)
    }

    @Test func exactMatchPressEntersPendingAndStartsAtDelay() {
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightCommand]), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == .start(Self.command))
        #expect(gesture.isHeld)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.change([], at: Self.origin + Self.minimum), bindings: Self.bindings) == .finish)
    }

    @Test func releaseAfterActivationButBeforeMinimumCancels() {
        var gesture = held()
        let time = Self.origin + Self.delay + Self.shortHoldMargin
        #expect(gesture.handle(Self.change([], at: time), bindings: Self.bindings) == .cancel)
    }

    @Test func releaseDuringPendingDoesNothingAndNewPressWorks() {
        var gesture = pending()
        #expect(gesture.handle(Self.change([], at: Self.origin + Self.early), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func nonModifierKeyDuringPendingSuppressesWithoutAction() {
        var gesture = pending()
        #expect(gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand, .rightShift], at: Self.late), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func escapeDuringPendingEmitsEscapeAndSuppresses() {
        var gesture = pending()
        #expect(gesture.handle(.otherKeyPressed(isEscape: true), bindings: Self.bindings) == .escape)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
    }

    @Test func supersetBindingDuringPendingStaysPendingAndKeepsPressTime() {
        var gesture = pending()
        let switchTime = Self.origin + Self.early
        #expect(gesture.handle(Self.change(Self.commandShift.keys, at: switchTime), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        // Activation is measured from the original press, not from the switch.
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == .start(Self.commandShift))
        #expect(gesture.handle(Self.change([], at: Self.origin + Self.minimum), bindings: Self.bindings) == .finish)
    }

    @Test func otherSupersetDuringPendingSuppressesWithoutAction() {
        var gesture = pending()
        #expect(gesture.handle(Self.change([.rightCommand, .leftShift]), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
    }

    @Test func activationTooEarlyIsIgnored() {
        var gesture = pending()
        #expect(gesture.handle(Self.activation(at: Self.origin + Self.early), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func releasingSecondBindingKeyDuringPendingGoesIdleAndHeldKeyStartsNothing() {
        var gesture = pending()
        #expect(gesture.handle(Self.change(Self.commandShift.keys, at: Self.origin + Self.early), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        #expect(gesture.handle(Self.change(Self.command.keys, at: Self.origin + Self.early), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change(Self.command.keys, at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, Self.command.keys, at: Self.late) == .start(Self.command))
    }

    @Test func repeatedPressedSetWhilePendingKeepsPhaseAndDeadline() {
        var gesture = pending()
        let deadline = gesture.activationDeadline
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.origin + Self.early), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        #expect(gesture.activationDeadline == deadline)
    }

    @Test func activationDeadlineExistsOnlyWhilePending() {
        let pressTime = Self.origin + Self.early
        var gesture = ShortcutGesture()
        #expect(gesture.activationDeadline == nil)
        _ = gesture.handle(Self.change([.rightCommand], at: pressTime), bindings: Self.bindings)
        #expect(gesture.activationDeadline == pressTime + Self.delay)
        #expect(held().activationDeadline == nil)
        #expect(suppressed().activationDeadline == nil)
    }

    @Test func activationOutsidePendingIsIgnored() {
        var idle = ShortcutGesture()
        #expect(idle.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(!idle.isHeld)

        var heldGesture = held()
        #expect(heldGesture.handle(Self.activation(at: Self.late), bindings: Self.bindings) == nil)
        #expect(heldGesture.isHeld)

        var suppressedGesture = suppressed()
        #expect(suppressedGesture.handle(Self.activation(at: Self.late), bindings: Self.bindings) == nil)
        #expect(!suppressedGesture.isHeld)
    }

    @Test func staleActivationFromEarlierPressIsIgnored() {
        var gesture = pending()
        let secondPress = Self.origin + Self.early
        _ = gesture.handle(Self.change([], at: secondPress), bindings: Self.bindings)
        _ = gesture.handle(Self.change([.rightCommand], at: secondPress), bindings: Self.bindings)
        // The first press's timer fires before the second press has waited the full delay.
        #expect(gesture.handle(Self.activation(at: Self.origin + Self.delay), bindings: Self.bindings) == nil)
        #expect(gesture.isPending)
        #expect(gesture.handle(Self.activation(at: secondPress + Self.early), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.activation(at: secondPress + Self.delay), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func activationAtExactDeadlineStartsWhenSubtractionWouldFallShort() throws {
        var gesture = ShortcutGesture()
        _ = gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings)
        let deadline = try #require(gesture.activationDeadline)
        // Guards that this press time is one where measuring elapsed time by subtraction rejected the deadline.
        #expect(deadline - Self.late < Self.delay)
        #expect(gesture.handle(Self.activation(at: deadline), bindings: Self.bindings) == .start(Self.command))
    }

    @Test func suspendDuringPendingReturnsFalseAndBlocksStart() {
        var gesture = pending()
        let wasHeld = gesture.suspend(pressed: [.rightCommand])
        #expect(!wasHeld)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func interruptDuringPendingReturnsFalseAndBlocksStart() {
        var gesture = pending()
        let interrupted = gesture.interrupt()
        #expect(!interrupted)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.activation(), bindings: Self.bindings) == nil)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func multiKeyBindingStartsWhenLastKeyGoesDown() {
        let bindings = [Self.commandShift]
        var gesture = ShortcutGesture()
        #expect(gesture.handle(Self.change([.rightShift]), bindings: bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightShift, .rightCommand], bindings: bindings) == .start(Self.commandShift))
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
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late + 1) == .start(Self.command))
    }

    @Test func unchangedPressedSetDoesNothing() {
        var gesture = held()
        #expect(gesture.handle(Self.change([.rightCommand], at: Self.late), bindings: Self.bindings) == nil)
        #expect(gesture.isHeld)
    }

    @Test func switchToSupersetBindingKeepsStartTime() {
        var gesture = held()
        let switchTime = Self.origin + Self.delay + Self.early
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
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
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
        #expect(gesture.handle(Self.change([]), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightOption]) == .start(Self.option))
    }

    @Test func suppressedEscapeEmitsEscape() {
        var gesture = suppressed()
        #expect(gesture.handle(.otherKeyPressed(isEscape: true), bindings: Self.bindings) == .escape)
    }

    @Test func suppressedNonEscapeKeyEmitsNothing() {
        var gesture = suppressed()
        #expect(gesture.handle(.otherKeyPressed(isEscape: false), bindings: Self.bindings) == nil)
    }

    @Test func suppressedStaysSuppressedAfterEscapeUntilAllKeysReleased() {
        var gesture = suppressed()
        #expect(gesture.handle(.otherKeyPressed(isEscape: true), bindings: Self.bindings) == .escape)
        #expect(gesture.handle(Self.activation(at: Self.late), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(!gesture.isHeld)
        // Exact match of another binding: idle would go pending, suppressed must not.
        #expect(gesture.handle(Self.change(Self.commandShift.keys, at: Self.late), bindings: Self.bindings) == nil)
        #expect(!gesture.isPending)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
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
        #expect(pressAndActivate(&gesture, [.rightOption], at: Self.late, bindings: [Self.option]) == .start(Self.option))
    }

    @Test func emptyBindingNeverMatches() {
        var gesture = ShortcutGesture()
        let bindings = [ShortcutBinding()]
        #expect(pressAndActivate(&gesture, [.rightCommand], bindings: bindings) == nil)
        #expect(gesture.handle(Self.change([]), bindings: bindings) == nil)
    }

    @Test func duplicateBindingFirstWins() {
        let first = ShortcutBinding(keys: [.rightCommand], language: "de_DE")
        let second = ShortcutBinding(keys: [.rightCommand], language: "fr_FR")
        var gesture = ShortcutGesture()
        #expect(pressAndActivate(&gesture, [.rightCommand], bindings: [first, second]) == .start(first))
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
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func suspendWithNoKeysPressedLeavesGestureIdle() {
        var idle = ShortcutGesture()
        let idleWasHeld = idle.suspend(pressed: [])
        #expect(!idleWasHeld)
        #expect(pressAndActivate(&idle, [.rightCommand]) == .start(Self.command))

        var heldGesture = held()
        let heldWasHeld = heldGesture.suspend(pressed: [])
        #expect(heldWasHeld)
        #expect(!heldGesture.isHeld)
        #expect(pressAndActivate(&heldGesture, [.rightOption], at: Self.late) == .start(Self.option))
    }

    @Test func interruptWhileHeldSuppressesUntilAllKeysUp() {
        var gesture = held()
        let interrupted = gesture.interrupt()
        #expect(interrupted)
        #expect(!gesture.isHeld)
        #expect(gesture.handle(Self.change([], at: Self.late), bindings: Self.bindings) == nil)
        #expect(pressAndActivate(&gesture, [.rightCommand], at: Self.late) == .start(Self.command))
    }

    @Test func interruptWhileIdleReturnsFalseAndStartsNormally() {
        var gesture = ShortcutGesture()
        let interrupted = gesture.interrupt()
        #expect(!interrupted)
        #expect(pressAndActivate(&gesture, [.rightCommand]) == .start(Self.command))
    }

    @Test func interruptWhileSuppressedReturnsFalse() {
        var gesture = suppressed()
        let interrupted = gesture.interrupt()
        #expect(!interrupted)
    }
}
