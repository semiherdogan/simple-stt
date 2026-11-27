import Carbon.HIToolbox
import Foundation
import IOKit.hidsystem

enum PushToTalkKey: String, CaseIterable, Sendable {
    case rightCommand
    case rightOption
    case rightControl

    var keyCode: Int {
        switch self {
        case .rightCommand: Int(kVK_RightCommand)
        case .rightOption: Int(kVK_RightOption)
        case .rightControl: Int(kVK_RightControl)
        }
    }

    // Device-dependent bit: the generic .maskCommand flag stays set while the left key is held.
    var deviceMask: UInt64 {
        switch self {
        case .rightCommand: UInt64(NX_DEVICERCMDKEYMASK)
        case .rightOption: UInt64(NX_DEVICERALTKEYMASK)
        case .rightControl: UInt64(NX_DEVICERCTLKEYMASK)
        }
    }

    var displayName: String {
        switch self {
        case .rightCommand: "Right Command"
        case .rightOption: "Right Option"
        case .rightControl: "Right Control"
        }
    }
}

enum PushToTalkEventKind: Sendable, Equatable {
    case flagsChanged
    case keyDown
}

enum PushToTalkDecoder {
    static func decode(
        kind: PushToTalkEventKind,
        keyCode: Int,
        flags: UInt64,
        timestamp: TimeInterval,
        trigger: PushToTalkKey
    ) -> PushToTalkGesture.Input? {
        switch kind {
        case .flagsChanged:
            guard keyCode == trigger.keyCode else { return nil }
            return flags & trigger.deviceMask != 0
                ? .triggerPressed(at: timestamp)
                : .triggerReleased(at: timestamp)
        case .keyDown:
            return .otherKeyPressed(isEscape: keyCode == Int(kVK_Escape))
        }
    }
}
