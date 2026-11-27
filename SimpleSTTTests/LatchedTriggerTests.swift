import Foundation
import Testing
@testable import SimpleSTT

struct LatchedTriggerTests {
    private static let origin: TimeInterval = 0
    private static let holdDuration: TimeInterval = 1

    // Mirrors the decode step in HotkeyMonitor.handle.
    private func flagsEvent(for key: PushToTalkKey, pressed: Bool, at time: TimeInterval, trigger: PushToTalkKey)
        -> PushToTalkGesture.Input? {
        PushToTalkDecoder.decode(
            kind: .flagsChanged,
            keyCode: key.keyCode,
            flags: pressed ? key.deviceMask : 0,
            timestamp: time,
            trigger: trigger
        )
    }

    @Test func settingChangeDuringHoldKeepsOldTriggerUntilRelease() {
        var latch = LatchedTrigger()
        var gesture = PushToTalkGesture()

        var trigger = latch.resolve(current: .rightCommand, gestureIsIdle: gesture.isIdle)
        let press = flagsEvent(for: .rightCommand, pressed: true, at: Self.origin, trigger: trigger)
        #expect(press.flatMap { gesture.handle($0) } == .start)

        trigger = latch.resolve(current: .rightOption, gestureIsIdle: gesture.isIdle)
        #expect(trigger == .rightCommand)
        let release = flagsEvent(for: .rightCommand, pressed: false, at: Self.origin + Self.holdDuration, trigger: trigger)
        #expect(release.flatMap { gesture.handle($0) } == .finish)
        #expect(gesture.isIdle)

        trigger = latch.resolve(current: .rightOption, gestureIsIdle: gesture.isIdle)
        #expect(trigger == .rightOption)
        let nextPress = flagsEvent(for: .rightOption, pressed: true, at: Self.origin + 2, trigger: trigger)
        #expect(nextPress.flatMap { gesture.handle($0) } == .start)
    }

    @Test func idleGestureFollowsSettingImmediately() {
        var latch = LatchedTrigger()
        #expect(latch.resolve(current: .rightCommand, gestureIsIdle: true) == .rightCommand)
        #expect(latch.resolve(current: .rightControl, gestureIsIdle: true) == .rightControl)
    }

    @Test func gestureReportsIdleOnlyOutsideAHold() {
        var gesture = PushToTalkGesture()
        #expect(gesture.isIdle)
        _ = gesture.handle(.triggerPressed(at: Self.origin))
        #expect(!gesture.isIdle)
        _ = gesture.handle(.otherKeyPressed(isEscape: false))
        #expect(!gesture.isIdle)
        _ = gesture.handle(.triggerReleased(at: Self.origin + Self.holdDuration))
        #expect(gesture.isIdle)
    }
}
