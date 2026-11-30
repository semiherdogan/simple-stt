import Foundation
import Testing
@testable import SimpleSTT

@MainActor
private final class FakeVolumeControl: OutputVolumeControlling {
    struct Device {
        var volume: Float?
        var settable = true
        var muted = false
    }

    var defaultUID: String?
    var devices: [String: Device] = [:]
    var readBackOffset: Float = 0
    var appliesWrites = true
    var failsWrites = false
    private(set) var writes: [(uid: String, volume: Float)] = []

    func defaultOutputDeviceUID() -> String? { defaultUID }
    func isVolumeSettable(deviceUID: String) -> Bool { devices[deviceUID]?.settable ?? false }
    func isMuted(deviceUID: String) -> Bool { devices[deviceUID]?.muted ?? false }
    func volume(deviceUID: String) -> Float? { devices[deviceUID]?.volume }

    func setVolume(_ volume: Float, deviceUID: String) -> Bool {
        guard devices[deviceUID] != nil, !failsWrites else { return false }
        writes.append((deviceUID, volume))
        if appliesWrites { devices[deviceUID]?.volume = volume + readBackOffset }
        return true
    }
}

@MainActor
private final class InMemoryDuckStore: OutputVolumeDuckStoring {
    var record: OutputVolumeDuck?

    func load() -> OutputVolumeDuck? { record }
    func save(_ duck: OutputVolumeDuck) { record = duck }
    func clear() { record = nil }
}

@MainActor
struct OutputVolumeDuckerTests {
    private static let speakers = "speakers"
    private static let headphones = "headphones"
    private static let original: Float = 0.5

    private let control = FakeVolumeControl()
    private let store = InMemoryDuckStore()

    private func makeDucker(isEnabled: @escaping () -> Bool = { true }) -> OutputVolumeDucker {
        OutputVolumeDucker(volumeControl: control, isEnabled: isEnabled, store: store)
    }

    private func configureSpeakers(volume: Float? = original) {
        control.defaultUID = Self.speakers
        control.devices[Self.speakers] = .init(volume: volume)
    }

    private var ducked: Float { Self.original * OutputVolumeDucker.duckingFactor }

    @Test func ducksToFactorAndRecords() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        #expect(control.devices[Self.speakers]?.volume == ducked)
        #expect(store.record == OutputVolumeDuck(deviceUID: Self.speakers, originalVolume: Self.original, appliedVolume: ducked))
    }

    @Test func secondStartWhileActiveDoesNothing() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        ducker.recordingStarted()
        #expect(control.writes.count == 1)
        #expect(store.record?.originalVolume == Self.original)
    }

    @Test func settingOffDoesNothing() {
        configureSpeakers()
        makeDucker(isEnabled: { false }).recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func noDeviceDoesNothing() {
        configureSpeakers()
        control.defaultUID = nil
        makeDucker().recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func notSettableDoesNothing() {
        configureSpeakers()
        control.devices[Self.speakers]?.settable = false
        makeDucker().recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func mutedDoesNothing() {
        configureSpeakers()
        control.devices[Self.speakers]?.muted = true
        makeDucker().recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func unreadableVolumeDoesNothing() {
        configureSpeakers(volume: nil)
        makeDucker().recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func zeroVolumeDoesNothing() {
        configureSpeakers(volume: 0)
        makeDucker().recordingStarted()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func endRestoresOriginalAndClears() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == Self.original)
        #expect(store.record == nil)
        ducker.recordingEnded()
        #expect(control.writes.count == 2)
    }

    @Test func endRestoresWhenReadBackDiffersWithinTolerance() {
        configureSpeakers()
        control.readBackOffset = OutputVolumeDucker.userChangeTolerance / 2
        let ducker = makeDucker()
        ducker.recordingStarted()
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == Self.original + control.readBackOffset)
        #expect(control.writes.last?.volume == Self.original)
        #expect(store.record == nil)
    }

    @Test func staleReadBackStoresTargetAndRestores() {
        configureSpeakers()
        control.appliesWrites = false
        let ducker = makeDucker()
        ducker.recordingStarted()
        #expect(store.record?.appliedVolume == ducked)
        control.devices[Self.speakers]?.volume = ducked
        control.appliesWrites = true
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == Self.original)
        #expect(store.record == nil)
    }

    @Test func quantizedReadBackIsStoredAsApplied() {
        configureSpeakers()
        control.readBackOffset = 0.004
        makeDucker().recordingStarted()
        #expect(store.record?.appliedVolume == ducked + 0.004)
    }

    @Test func failedSetVolumeRemembersNothing() {
        configureSpeakers()
        control.failsWrites = true
        let ducker = makeDucker()
        ducker.recordingStarted()
        ducker.recordingEnded()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func fineStepUserChangeIsRespected() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        let userVolume = ducked + 1.0 / 64.0
        control.devices[Self.speakers]?.volume = userVolume
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == userVolume)
        #expect(control.writes.count == 1)
    }

    @Test func userDefaultsStoreRoundTrip() throws {
        let suite = "SimpleSTTTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsOutputVolumeDuckStore(defaults: defaults)
        #expect(store.load() == nil)
        let duck = OutputVolumeDuck(deviceUID: Self.speakers, originalVolume: Self.original, appliedVolume: ducked)
        store.save(duck)
        #expect(store.load() == duck)
        store.clear()
        #expect(store.load() == nil)
    }

    @Test func endLeavesVolumeChangedByUser() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        let userVolume = ducked + OutputVolumeDucker.userChangeTolerance * 3
        control.devices[Self.speakers]?.volume = userVolume
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == userVolume)
        #expect(control.writes.count == 1)
        #expect(store.record == nil)
    }

    @Test func endWithoutDuckIsNoOp() {
        configureSpeakers()
        makeDucker().recordingEnded()
        #expect(control.writes.isEmpty)
    }

    @Test func defaultDeviceChangeRestoresOriginalDeviceOnly() {
        configureSpeakers()
        control.devices[Self.headphones] = .init(volume: 0.9)
        let ducker = makeDucker()
        ducker.recordingStarted()
        control.defaultUID = Self.headphones
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == Self.original)
        #expect(control.devices[Self.headphones]?.volume == 0.9)
    }

    @Test func vanishedDeviceWritesNothingAndClears() {
        configureSpeakers()
        let ducker = makeDucker()
        ducker.recordingStarted()
        control.devices[Self.speakers] = nil
        ducker.recordingEnded()
        #expect(control.writes.count == 1)
        #expect(store.record == nil)
    }

    @Test func disablingDuringDuckStillRestores() {
        configureSpeakers()
        var isEnabled = true
        let ducker = makeDucker(isEnabled: { isEnabled })
        ducker.recordingStarted()
        isEnabled = false
        ducker.recordingEnded()
        #expect(control.devices[Self.speakers]?.volume == Self.original)
    }

    @Test func unexpectedExitRestoresWhenVolumeStillApplied() {
        configureSpeakers(volume: ducked)
        store.record = OutputVolumeDuck(deviceUID: Self.speakers, originalVolume: Self.original, appliedVolume: ducked)
        makeDucker().restoreAfterUnexpectedExit()
        #expect(control.devices[Self.speakers]?.volume == Self.original)
        #expect(store.record == nil)
    }

    @Test func unexpectedExitLeavesVolumeChangedByUser() {
        let userVolume = ducked + OutputVolumeDucker.userChangeTolerance * 3
        configureSpeakers(volume: userVolume)
        store.record = OutputVolumeDuck(deviceUID: Self.speakers, originalVolume: Self.original, appliedVolume: ducked)
        makeDucker().restoreAfterUnexpectedExit()
        #expect(control.writes.isEmpty)
        #expect(store.record == nil)
    }

    @Test func unexpectedExitWithoutRecordIsNoOp() {
        configureSpeakers()
        makeDucker().restoreAfterUnexpectedExit()
        #expect(control.writes.isEmpty)
    }
}
