struct LatchedTrigger: Sendable, Equatable {
    private var latched: PushToTalkKey?

    init() {}

    // While the gesture is idle the current setting is adopted; during a gesture the adopted key stays.
    mutating func resolve(current: PushToTalkKey, gestureIsIdle: Bool) -> PushToTalkKey {
        if gestureIsIdle || latched == nil {
            latched = current
        }
        return latched ?? current
    }
}
