import Carbon.HIToolbox
import IOKit.hidsystem
import Testing
@testable import SimpleSTT

struct PushToTalkKeyTests {
    private static let timestamp: TimeInterval = 12.5
    private static let escapeCode = Int(kVK_Escape)
    private static let genericCommandFlag: UInt64 = 0x100000
    private static let letterCode = Int(kVK_ANSI_C)

    @Test func keyCodesAndMasks() {
        #expect(PushToTalkKey.rightCommand.keyCode == Int(kVK_RightCommand))
        #expect(PushToTalkKey.rightOption.keyCode == Int(kVK_RightOption))
        #expect(PushToTalkKey.rightControl.keyCode == Int(kVK_RightControl))
        #expect(PushToTalkKey.rightCommand.deviceMask == UInt64(NX_DEVICERCMDKEYMASK))
        #expect(PushToTalkKey.rightOption.deviceMask == UInt64(NX_DEVICERALTKEYMASK))
        #expect(PushToTalkKey.rightControl.deviceMask == UInt64(NX_DEVICERCTLKEYMASK))
    }

    @Test(arguments: PushToTalkKey.allCases)
    func displayNameIsNotEmpty(key: PushToTalkKey) {
        #expect(!key.displayName.isEmpty)
    }

    @Test(arguments: PushToTalkKey.allCases)
    func pressedWhenDeviceMaskSet(key: PushToTalkKey) {
        let input = PushToTalkDecoder.decode(
            kind: .flagsChanged, keyCode: key.keyCode,
            flags: key.deviceMask | Self.genericCommandFlag,
            timestamp: Self.timestamp, trigger: key
        )
        #expect(input == .triggerPressed(at: Self.timestamp))
    }

    @Test(arguments: PushToTalkKey.allCases)
    func releasedWhenDeviceMaskClear(key: PushToTalkKey) {
        // Generic flag still set because the left key is held: must count as released.
        let input = PushToTalkDecoder.decode(
            kind: .flagsChanged, keyCode: key.keyCode,
            flags: Self.genericCommandFlag,
            timestamp: Self.timestamp, trigger: key
        )
        #expect(input == .triggerReleased(at: Self.timestamp))
    }

    @Test func flagsChangedForOtherModifierIsIgnored() {
        let input = PushToTalkDecoder.decode(
            kind: .flagsChanged, keyCode: PushToTalkKey.rightOption.keyCode,
            flags: PushToTalkKey.rightOption.deviceMask,
            timestamp: Self.timestamp, trigger: .rightCommand
        )
        #expect(input == nil)
    }

    @Test func keyDownBecomesOtherKeyPressed() {
        let letter = PushToTalkDecoder.decode(
            kind: .keyDown, keyCode: Self.letterCode, flags: 0,
            timestamp: Self.timestamp, trigger: .rightCommand
        )
        let escape = PushToTalkDecoder.decode(
            kind: .keyDown, keyCode: Self.escapeCode, flags: 0,
            timestamp: Self.timestamp, trigger: .rightCommand
        )
        #expect(letter == .otherKeyPressed(isEscape: false))
        #expect(escape == .otherKeyPressed(isEscape: true))
    }

    @Test func keyDownWithTriggerKeyCodeStillOtherKey() {
        let input = PushToTalkDecoder.decode(
            kind: .keyDown, keyCode: PushToTalkKey.rightCommand.keyCode, flags: 0,
            timestamp: Self.timestamp, trigger: .rightCommand
        )
        #expect(input == .otherKeyPressed(isEscape: false))
    }
}
