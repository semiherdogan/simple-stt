import Foundation

struct OutputVolumeDuck: Codable, Equatable {
    let deviceUID: String
    let originalVolume: Float
    let appliedVolume: Float
}

@MainActor
protocol OutputVolumeDuckStoring {
    func load() -> OutputVolumeDuck?
    func save(_ duck: OutputVolumeDuck)
    func clear()
}

@MainActor
struct UserDefaultsOutputVolumeDuckStore: OutputVolumeDuckStoring {
    static let suiteName = "SimpleSTT.OutputVolumeDucker"
    static let recordKey = "outputVolumeDuck"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults(suiteName: suiteName) ?? .standard) {
        self.defaults = defaults
    }

    func load() -> OutputVolumeDuck? {
        defaults.data(forKey: Self.recordKey).flatMap { try? JSONDecoder().decode(OutputVolumeDuck.self, from: $0) }
    }

    func save(_ duck: OutputVolumeDuck) {
        guard let data = try? JSONEncoder().encode(duck) else { return }
        defaults.set(data, forKey: Self.recordKey)
    }

    func clear() {
        defaults.removeObject(forKey: Self.recordKey)
    }
}

@MainActor
final class OutputVolumeDucker {
    nonisolated static let duckingFactor: Float = 0.2
    nonisolated static let userChangeTolerance: Float = 0.01

    private let volumeControl: any OutputVolumeControlling
    private let isEnabled: () -> Bool
    private let store: any OutputVolumeDuckStoring
    private var activeDuck: OutputVolumeDuck?

    init(
        volumeControl: any OutputVolumeControlling,
        isEnabled: @escaping () -> Bool,
        store: any OutputVolumeDuckStoring
    ) {
        self.volumeControl = volumeControl
        self.isEnabled = isEnabled
        self.store = store
    }

    func recordingStarted() {
        guard activeDuck == nil, isEnabled(),
              let uid = volumeControl.defaultOutputDeviceUID(),
              volumeControl.isVolumeSettable(deviceUID: uid),
              !volumeControl.isMuted(deviceUID: uid),
              let current = volumeControl.volume(deviceUID: uid) else { return }
        let target = current * Self.duckingFactor
        guard target < current, volumeControl.setVolume(target, deviceUID: uid) else { return }
        // Trust the read back (device quantization) only if it confirms the write; CoreAudio may still report the old level.
        let readBack = volumeControl.volume(deviceUID: uid)
        let applied = readBack.flatMap { abs($0 - target) < abs($0 - current) ? $0 : nil } ?? target
        let duck = OutputVolumeDuck(deviceUID: uid, originalVolume: current, appliedVolume: applied)
        activeDuck = duck
        store.save(duck)
    }

    func recordingEnded() {
        guard let duck = activeDuck else { return }
        activeDuck = nil
        restore(duck)
    }

    func restoreAfterUnexpectedExit() {
        guard let duck = store.load() else { return }
        restore(duck)
    }

    private func restore(_ duck: OutputVolumeDuck) {
        defer { store.clear() }
        guard let current = volumeControl.volume(deviceUID: duck.deviceUID),
              abs(current - duck.appliedVolume) <= Self.userChangeTolerance else { return }
        _ = volumeControl.setVolume(duck.originalVolume, deviceUID: duck.deviceUID)
    }
}
