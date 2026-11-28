import Foundation
import Testing
@testable import SimpleSTT

struct AudioLevelMeterTests {
    private static let capacity = 4
    private static let accuracy: Float = 0.0001
    private static let windowerAccuracy: Float = 0.000001
    private static let fullScaleACRMS: Float = 1
    private static let silentACRMS: Float = 0
    private static let windowsPerSecond = 50
    private static let offset: Int16 = 250
    private static let amplitude: Int16 = 1000
    private static let int16FullScale = Float(AudioLevelMath.int16FullScale)

    private static func collect(_ windower: inout LevelWindower, _ samples: [Int16]) -> [Float] {
        var levels: [Float] = []
        samples.withUnsafeBufferPointer { windower.consume($0) { levels.append($0) } }
        return levels
    }

    private static func constantSamples(_ value: Int16, count: Int) -> [Int16] {
        Array(repeating: value, count: count)
    }

    private static func alternatingSamples(_ high: Int16, _ low: Int16, count: Int) -> [Int16] {
        (0..<count).map { $0.isMultiple(of: 2) ? high : low }
    }

    private static func acRMS(decibels: Float) -> Float {
        pow(10, decibels / 20)
    }

    private static func isClose(_ value: Float, _ expected: Float, accuracy: Float = accuracy) -> Bool {
        abs(value - expected) < accuracy
    }

    @Test func snapshotIsZeroPaddedOldestToNewest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        #expect(meter.snapshot() == [0, 0, 0, 0])

        meter.push(acRMS: Self.fullScaleACRMS)
        meter.push(acRMS: Self.silentACRMS)
        meter.push(acRMS: Self.fullScaleACRMS)
        #expect(meter.snapshot() == [0, 1, 0, 1])
    }

    @Test func overflowDropsOldest() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        let sequence = [Self.fullScaleACRMS, Self.silentACRMS, Self.fullScaleACRMS, Self.silentACRMS, Self.fullScaleACRMS, Self.fullScaleACRMS]
        for acRMS in sequence { meter.push(acRMS: acRMS) }

        #expect(meter.snapshot() == [1, 0, 1, 1])
    }

    @Test func resetClears() {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(acRMS: Self.fullScaleACRMS)
        meter.reset()

        #expect(meter.snapshot() == [0, 0, 0, 0])
        meter.push(acRMS: Self.fullScaleACRMS)
        #expect(meter.snapshot() == [0, 0, 0, 1])
    }

    // After -10 dB the ceiling is -7, decayed one window to -7.12: -20 dB maps to (-20 - (-29.12)) / 22 = 0.4145.
    @Test func scaleSurvivesReset() throws {
        let meter = AudioLevelMeter(capacity: Self.capacity)
        meter.push(acRMS: Self.acRMS(decibels: -10))
        meter.reset()
        meter.push(acRMS: Self.acRMS(decibels: -20))

        // A fresh scale would map -20 dB to (-20 - (-39)) / 22 = 0.864; the kept one maps it lower.
        #expect(meter.snapshot().dropLast().allSatisfy { $0 == 0 })
        let level = try #require(meter.snapshot().last)
        #expect(Self.isClose(level, 0.41455))
    }

    // Resting ceiling -32, floor -54: (-42 - (-54)) / 22 = 0.545.
    @Test func quietSourceKeepsMinimumCeiling() {
        var scale = AdaptiveLevelScale()
        let level = scale.level(acRMS: Self.acRMS(decibels: -42))
        #expect(Self.isClose(level, 0.54545))
        #expect(scale.ceiling == -32)
    }

    // -56 dB is the measured median silence of the USB microphone after offset removal, below the -54 floor.
    @Test func usbMicrophoneSilenceMapsToZero() {
        var scale = AdaptiveLevelScale()
        #expect(scale.level(acRMS: Self.acRMS(decibels: -56)) == 0)
        #expect(scale.ceiling == -32)
    }

    // -10 dB lifts the ceiling to -7 (0.864); -30 dB then sits below the decayed floor of -29.12, so 0.
    @Test func loudSourceRaisesCeilingAndQuieterWindowMapsLow() {
        var scale = AdaptiveLevelScale()
        let loud = scale.level(acRMS: Self.acRMS(decibels: -10))
        #expect(Self.isClose(scale.ceiling, -7))
        #expect(Self.isClose(loud, 0.86364))

        let quieter = scale.level(acRMS: Self.acRMS(decibels: -30))
        #expect(quieter == 0)
    }

    // 6 dB per second: ceiling -7 becomes -13 after 50 windows, then stops at the -32 resting ceiling.
    @Test func ceilingDecaysAtStatedRateAndStopsAtMinimum() {
        var scale = AdaptiveLevelScale()
        _ = scale.level(acRMS: Self.acRMS(decibels: -10))
        for _ in 0..<Self.windowsPerSecond { _ = scale.level(acRMS: Self.silentACRMS) }
        #expect(abs(scale.ceiling - -13) < 0.001)

        for _ in 0..<(Self.windowsPerSecond * 4) { _ = scale.level(acRMS: Self.silentACRMS) }
        #expect(scale.ceiling == -32)
    }

    @Test func fullScaleKeepsMaximumCeilingAndMapsToOne() {
        var scale = AdaptiveLevelScale()
        #expect(scale.level(acRMS: Self.fullScaleACRMS) == 1)
        #expect(scale.ceiling == 0)
        #expect(scale.level(acRMS: Self.fullScaleACRMS) == 1)
        #expect(scale.ceiling == 0)
    }

    @Test func zeroLevelMapsToZero() {
        var scale = AdaptiveLevelScale()
        #expect(scale.level(acRMS: Self.silentACRMS) == 0)
    }

    @Test func constantOffsetProducesZeroLevel() throws {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.constantSamples(Self.offset, count: AudioLevelMath.windowSampleCount))
        let level = try #require(levels.first)
        #expect(levels.count == 1)
        #expect(Self.isClose(level, 0, accuracy: Self.windowerAccuracy))
    }

    @Test func offsetDoesNotChangeLevel() throws {
        var plainWindower = LevelWindower()
        var offsetWindower = LevelWindower()
        let count = AudioLevelMath.windowSampleCount
        let plain = Self.collect(&plainWindower, Self.alternatingSamples(Self.amplitude, -Self.amplitude, count: count))
        let shifted = Self.collect(
            &offsetWindower,
            Self.alternatingSamples(Self.amplitude + Self.offset, -Self.amplitude + Self.offset, count: count)
        )
        let plainLevel = try #require(plain.first)
        let shiftedLevel = try #require(shifted.first)

        // Alternating +1000 and -1000 has AC RMS 1000 counts.
        #expect(Self.isClose(plainLevel, Float(Self.amplitude) / Self.int16FullScale, accuracy: Self.windowerAccuracy))
        #expect(Self.isClose(shiftedLevel, plainLevel, accuracy: Self.windowerAccuracy))
    }

    @Test func fullScaleAlternatingSamplesProduceFullScaleLevel() throws {
        var windower = LevelWindower()
        let levels = Self.collect(&windower, Self.alternatingSamples(Int16.max, Int16.min, count: AudioLevelMath.windowSampleCount))
        let level = try #require(levels.first)
        #expect(levels.count == 1)
        #expect(Self.isClose(level, Self.fullScaleACRMS))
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

    // Half a window of 1250 then half of -750 has AC RMS 1000; dropping carried sum reads ~960, carried squares ~468.
    @Test func remainderCarriesBothSumsAcrossCalls() {
        var windower = LevelWindower()
        let half = AudioLevelMath.windowSampleCount / 2
        let first = Self.collect(&windower, Self.constantSamples(Self.amplitude + Self.offset, count: half))
        let second = Self.collect(&windower, Self.constantSamples(-Self.amplitude + Self.offset, count: half))

        #expect(first.isEmpty)
        #expect(second.count == 1)
        #expect(Self.isClose(second.first ?? .zero, Float(Self.amplitude) / Self.int16FullScale, accuracy: Self.windowerAccuracy))
    }

    // A stale running sum would make the second window read about 901 counts instead of 1000.
    @Test func sumsResetAfterEachWindow() {
        var windower = LevelWindower()
        let count = AudioLevelMath.windowSampleCount
        let samples = Self.alternatingSamples(Self.amplitude + Self.offset, -Self.amplitude + Self.offset, count: count)
        let first = Self.collect(&windower, samples)
        let second = Self.collect(&windower, samples)
        let expected = Float(Self.amplitude) / Self.int16FullScale

        #expect(first.count == 1)
        #expect(second.count == 1)
        #expect(Self.isClose(second.first ?? .zero, expected, accuracy: Self.windowerAccuracy))
    }
}
