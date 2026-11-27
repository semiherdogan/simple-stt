import Foundation
import Testing
@testable import SimpleSTT

struct AudioLevelMeterTests {
    private static let capacity = 4
    private static let accuracy: Float = 0.0001
    private static let halfLevel: Float = 0.5
    private static let int16Max = Int16.max
    private static let overshootLevel: Float = 3
    private static let negativeLevel: Float = -3

    private static func collect(_ windower: inout LevelWindower, _ samples: [Int16]) -> [Float] {
        var levels: [Float] = []
        samples.withUnsafeBufferPointer { windower.consume($0) { levels.append($0) } }
        return levels
    }

    private static func constantSamples(_ value: Int16, count: Int) -> [Int16] {
        Array(repeating: value, count: count)
    }

    @Test func snapshotIsZeroPaddedOldestToNewest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        #expect(meter.snapshot() == [0, 0, 0, 0])

        meter.push(0.25)
        meter.push(Self.halfLevel)
        #expect(meter.snapshot() == [0, 0, 0.25, Self.halfLevel])
    }

    @Test func overflowDropsOldest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        for value in stride(from: Float(0.1), through: 0.6, by: 0.1) { meter.push(value) }

        let snapshot = meter.snapshot()
        #expect(snapshot.count == Self.capacity)
        #expect(snapshot == [0.3, 0.4, 0.5, 0.6])
    }

    @Test func resetClears() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(Self.halfLevel)
        meter.reset()

        #expect(meter.snapshot() == [0, 0, 0, 0])
        meter.push(0.25)
        #expect(meter.snapshot() == [0, 0, 0, 0.25])
    }

    @Test func pushClampsOutOfRangeLevels() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(Self.overshootLevel)
        meter.push(Self.negativeLevel)
        #expect(meter.snapshot() == [0, 0, 1, 0])
    }

    @Test func silenceMapsToZero() {
        #expect(AudioLevelMath.normalizedLevel(rms: 0) == 0)
    }

    @Test func fullScaleMapsToOne() {
        #expect(AudioLevelMath.normalizedLevel(rms: 1) == 1)
    }

    @Test func knownRMSMapsLinearlyInDecibels() {
        let midpointDecibels = Double(AudioLevelMath.floorDecibels + AudioLevelMath.ceilingDecibels) / 2
        let rms = Float(pow(10, midpointDecibels / Double(AudioLevelMath.decibelsPerDecade)))
        #expect(abs(AudioLevelMath.normalizedLevel(rms: rms) - Self.halfLevel) < Self.accuracy)
    }

    @Test func outOfRangeValuesClamp() {
        let belowFloor = Float(pow(10, Double(AudioLevelMath.floorDecibels - 20) / Double(AudioLevelMath.decibelsPerDecade)))
        #expect(AudioLevelMath.normalizedLevel(rms: belowFloor) == 0)
        #expect(AudioLevelMath.normalizedLevel(rms: Self.overshootLevel) == 1)
    }

    @Test func fullScaleSamplesProduceTopLevel() {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.constantSamples(Self.int16Max, count: AudioLevelMath.windowSampleCount))
        #expect(levels == [1])
    }

    @Test func zeroSamplesProduceSilentLevel() {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.constantSamples(0, count: AudioLevelMath.windowSampleCount))
        #expect(levels == [0])
    }

    @Test func inputShorterThanWindowEmitsNothing() {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.constantSamples(1, count: AudioLevelMath.windowSampleCount - 1))
        #expect(levels.isEmpty)
    }

    @Test func inputLongerThanWindowEmitsPerWindow() {
        var windower = LevelWindower()
        let count = 2 * AudioLevelMath.windowSampleCount + AudioLevelMath.windowSampleCount / 2
        #expect(Self.collect(&windower, Self.constantSamples(1, count: count)).count == 2)
    }

    @Test func remainderCarriesAcrossCalls() {
        var windower = LevelWindower()
        let half = AudioLevelMath.windowSampleCount / 2
        let first = Self.collect(&windower, Self.constantSamples(Self.int16Max, count: half))
        let second = Self.collect(&windower, Self.constantSamples(Self.int16Max, count: half))
        let third = Self.collect(&windower, Self.constantSamples(Self.int16Max, count: AudioLevelMath.windowSampleCount))

        #expect(first.isEmpty)
        #expect(second == [1])
        #expect(third == [1])
    }
}
