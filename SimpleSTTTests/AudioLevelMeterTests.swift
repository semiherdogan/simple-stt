import Foundation
import Testing
@testable import SimpleSTT

struct AudioLevelMeterTests {
    private static let capacity = 4
    private static let accuracy: Float = 0.0001
    private static let int16Max = Int16.max
    private static let fullScaleRMS: Float = 1
    private static let silentRMS: Float = 0
    private static let windowsPerSecond = 50

    private static func collect(_ windower: inout LevelWindower, _ samples: [Int16]) -> [Float] {
        var levels: [Float] = []
        samples.withUnsafeBufferPointer { windower.consume($0) { levels.append($0) } }
        return levels
    }

    private static func constantSamples(_ value: Int16, count: Int) -> [Int16] {
        Array(repeating: value, count: count)
    }

    private static func rms(decibels: Float) -> Float {
        pow(10, decibels / 20)
    }

    private static func isClose(_ value: Float, _ expected: Float) -> Bool {
        abs(value - expected) < accuracy
    }

    @Test func snapshotIsZeroPaddedOldestToNewest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        #expect(meter.snapshot() == [0, 0, 0, 0])

        meter.push(rms: Self.fullScaleRMS)
        meter.push(rms: Self.silentRMS)
        meter.push(rms: Self.fullScaleRMS)
        #expect(meter.snapshot() == [0, 1, 0, 1])
    }

    @Test func overflowDropsOldest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        let sequence = [Self.fullScaleRMS, Self.silentRMS, Self.fullScaleRMS, Self.silentRMS, Self.fullScaleRMS, Self.fullScaleRMS]
        for rms in sequence { meter.push(rms: rms) }

        #expect(meter.snapshot() == [1, 0, 1, 1])
    }

    @Test func resetClears() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(rms: Self.fullScaleRMS)
        meter.reset()

        #expect(meter.snapshot() == [0, 0, 0, 0])
        meter.push(rms: Self.fullScaleRMS)
        #expect(meter.snapshot() == [0, 0, 0, 1])
    }

    @Test func scaleSurvivesReset() throws {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(rms: Self.rms(decibels: -10))
        meter.reset()
        meter.push(rms: Self.rms(decibels: -30))

        // A fresh scale would pin -30 dB at the top; the kept one maps it low.
        #expect(meter.snapshot().dropLast().allSatisfy { $0 == 0 })
        let level = try #require(meter.snapshot().last)
        #expect(Self.isClose(level, 0.0848))
    }

    @Test func quietSourceKeepsMinimumCeiling() {
        var scale = AdaptiveLevelScale()
        let level = scale.level(rms: Self.rms(decibels: -42))
        #expect(Self.isClose(level, 0.72))
        #expect(scale.ceiling == -35)
    }

    @Test func loudSourceRaisesCeilingAndQuieterWindowMapsLow() {
        var scale = AdaptiveLevelScale()
        let loud = scale.level(rms: Self.rms(decibels: -10))
        #expect(Self.isClose(scale.ceiling, -7))
        #expect(Self.isClose(loud, 0.88))

        let quieter = scale.level(rms: Self.rms(decibels: -30))
        #expect(Self.isClose(quieter, 0.0848))
    }

    @Test func ceilingDecaysAtStatedRateAndStopsAtMinimum() {
        var scale = AdaptiveLevelScale()
        _ = scale.level(rms: Self.rms(decibels: -10))
        for _ in 0..<Self.windowsPerSecond { _ = scale.level(rms: Self.silentRMS) }
        #expect(abs(scale.ceiling - -13) < 0.001)

        for _ in 0..<(Self.windowsPerSecond * 4) { _ = scale.level(rms: Self.silentRMS) }
        #expect(scale.ceiling == -35)
    }

    @Test func fullScaleKeepsMaximumCeilingAndMapsToOne() {
        var scale = AdaptiveLevelScale()
        #expect(scale.level(rms: Self.fullScaleRMS) == 1)
        #expect(scale.ceiling == 0)
        #expect(scale.level(rms: Self.fullScaleRMS) == 1)
        #expect(scale.ceiling == 0)
    }

    @Test func zeroRMSMapsToZero() {
        var scale = AdaptiveLevelScale()
        #expect(scale.level(rms: Self.silentRMS) == 0)
    }

    @Test func fullScaleSamplesProduceFullScaleRMS() throws {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.constantSamples(Self.int16Max, count: AudioLevelMath.windowSampleCount))
        let rms = try #require(levels.first)
        #expect(levels.count == 1)
        #expect(Self.isClose(rms, 1))
    }

    @Test func zeroSamplesProduceSilentRMS() {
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
        #expect(second.count == 1)
        #expect(Self.isClose(second.first ?? .zero, Self.fullScaleRMS))
        #expect(third.count == 1)
    }
}
