import Foundation
import IOKit.hidsystem

// Case order is the canonical display order of a shortcut.
enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case leftControl
    case rightControl
    case leftOption
    case rightOption
    case leftCommand
    case rightCommand
    case leftShift
    case rightShift
    case function

    // Device-dependent bits: the generic flags cannot tell the left key from the right one.
    var flagMask: UInt64 {
        switch self {
        case .leftControl: UInt64(NX_DEVICELCTLKEYMASK)
        case .rightControl: UInt64(NX_DEVICERCTLKEYMASK)
        case .leftOption: UInt64(NX_DEVICELALTKEYMASK)
        case .rightOption: UInt64(NX_DEVICERALTKEYMASK)
        case .leftCommand: UInt64(NX_DEVICELCMDKEYMASK)
        case .rightCommand: UInt64(NX_DEVICERCMDKEYMASK)
        case .leftShift: UInt64(NX_DEVICELSHIFTKEYMASK)
        case .rightShift: UInt64(NX_DEVICERSHIFTKEYMASK)
        case .function: UInt64(NX_SECONDARYFNMASK)
        }
    }

    var displayName: String {
        switch self {
        case .leftControl: "Left Control"
        case .rightControl: "Right Control"
        case .leftOption: "Left Option"
        case .rightOption: "Right Option"
        case .leftCommand: "Left Command"
        case .rightCommand: "Right Command"
        case .leftShift: "Left Shift"
        case .rightShift: "Right Shift"
        case .function: "Fn"
        }
    }

    static func pressed(inFlags flags: UInt64) -> Set<ModifierKey> {
        Set(allCases.filter { flags & $0.flagMask != 0 })
    }
}
