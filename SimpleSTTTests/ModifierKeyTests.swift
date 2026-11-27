import AppKit
import IOKit.hidsystem
import Testing
@testable import SimpleSTT

struct ModifierKeyTests {
    private static let expectedMasks: [ModifierKey: UInt64] = [
        .leftControl: UInt64(NX_DEVICELCTLKEYMASK),
        .rightControl: UInt64(NX_DEVICERCTLKEYMASK),
        .leftOption: UInt64(NX_DEVICELALTKEYMASK),
        .rightOption: UInt64(NX_DEVICERALTKEYMASK),
        .leftShift: UInt64(NX_DEVICELSHIFTKEYMASK),
        .rightShift: UInt64(NX_DEVICERSHIFTKEYMASK),
        .leftCommand: UInt64(NX_DEVICELCMDKEYMASK),
        .rightCommand: UInt64(NX_DEVICERCMDKEYMASK),
        .function: UInt64(NX_SECONDARYFNMASK),
    ]
    // Generic modifier bits stay set while either side is held, so they must not decode to a key.
    private static let unrelatedFlags = UInt64(
        NSEvent.ModifierFlags([.command, .option, .control, .shift, .capsLock, .numericPad]).rawValue
    )

    @Test(arguments: ModifierKey.allCases)
    func maskMatchesDeviceBit(key: ModifierKey) {
        #expect(key.flagMask == Self.expectedMasks[key])
    }

    @Test(arguments: ModifierKey.allCases)
    func singleBitDecodesToKey(key: ModifierKey) {
        #expect(ModifierKey.pressed(inFlags: key.flagMask) == [key])
        #expect(ModifierKey.pressed(inFlags: key.flagMask | Self.unrelatedFlags) == [key])
    }

    @Test(arguments: ModifierKey.allCases)
    func displayNameIsNotEmpty(key: ModifierKey) {
        #expect(!key.displayName.isEmpty)
    }

    @Test func combinationDecodesToAllKeys() {
        let flags = ModifierKey.rightCommand.flagMask | ModifierKey.leftShift.flagMask | ModifierKey.function.flagMask
        #expect(ModifierKey.pressed(inFlags: flags) == [.rightCommand, .leftShift, .function])
    }

    @Test func allBitsDecodeToAllKeys() {
        let flags = ModifierKey.allCases.reduce(UInt64(0)) { $0 | $1.flagMask }
        #expect(ModifierKey.pressed(inFlags: flags) == Set(ModifierKey.allCases))
    }

    @Test func unrelatedBitsDecodeToNothing() {
        #expect(ModifierKey.pressed(inFlags: Self.unrelatedFlags).isEmpty)
        #expect(ModifierKey.pressed(inFlags: 0).isEmpty)
    }

    @Test func legacyRawValuesAreStable() {
        #expect(ModifierKey(rawValue: "rightCommand") == .rightCommand)
        #expect(ModifierKey(rawValue: "rightOption") == .rightOption)
        #expect(ModifierKey(rawValue: "rightControl") == .rightControl)
    }

    @Test func bindingDisplayNameUsesCanonicalOrder() {
        let binding = ShortcutBinding(keys: [.rightShift, .rightCommand])
        #expect(binding.displayName == "Right Command + Right Shift")
    }

    @Test func emptyBindingHasEmptyDisplayName() {
        #expect(ShortcutBinding().displayName.isEmpty)
    }
}
