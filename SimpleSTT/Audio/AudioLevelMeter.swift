import Foundation
import Synchronization

enum AudioLevelMath {
    static let windowSampleCount = 320
    static let windowDuration = Float(windowSampleCount) / Float(AudioRecorder.targetSampleRate)
    static let decibelsPerDecade: Float = 20
    static let int16FullScale: Double = 32_768
    static let silentACRMS: Float = 0
    static let levelRange: ClosedRange<Float> = 0...1

    static func decibels(acRMS: Float) -> Float {
        decibelsPerDecade * log10(acRMS)
    }
}

// Maps window levels onto a range that follows the loudest recent input, so any microphone fills the bars.
struct AdaptiveLevelScale: Sendable, Equatable {
    static let dynamicRange: Float = 22
    // Resting range chosen from built-in and USB microphone recordings so room noise stays below the floor.
    static let minimumCeiling: Float = -32
    static let maximumCeiling: Float = 0
    // Keeps loud speech near the top without pinning every bar.
    static let headroom: Float = 3
    // Slow enough not to pump between syllables, fast enough to recover after a loud noise.
    static let decayPerSecond: Float = 6
    static let decayPerWindow = decayPerSecond * AudioLevelMath.windowDuration
    private static let peakRange = (minimumCeiling - headroom)...(maximumCeiling - headroom)

    private var peak = AdaptiveLevelScale.peakRange.lowerBound

    var ceiling: Float { peak + Self.headroom }

    // Every window ages the peak, silent ones included.
    mutating func level(acRMS: Float) -> Float {
        let decayed = peak - Self.decayPerWindow
        guard acRMS > AudioLevelMath.silentACRMS else {
            peak = max(decayed, Self.peakRange.lowerBound)
            return AudioLevelMath.levelRange.lowerBound
        }
        let decibels = AudioLevelMath.decibels(acRMS: acRMS)
        peak = min(max(max(decibels, decayed), Self.peakRange.lowerBound), Self.peakRange.upperBound)
        let floor = ceiling - Self.dynamicRange
        let level = (decibels - floor) / Self.dynamicRange
        return min(max(level, AudioLevelMath.levelRange.lowerBound), AudioLevelMath.levelRange.upperBound)
    }
}

// Accumulates sums instead of storing samples, so the audio thread never allocates.
struct LevelWindower {
    private var sum: Double = .zero
    private var sumOfSquares: Double = .zero
    private var sampleCount = Int.zero

    mutating func consume(_ samples: UnsafeBufferPointer<Int16>, emit: (Float) -> Void) {
        for sample in samples {
            let value = Double(sample)
            sum += value
            sumOfSquares += value * value
            sampleCount += 1
            guard sampleCount == AudioLevelMath.windowSampleCount else { continue }
            // Some USB microphones add a constant offset that plain RMS would read as sound.
            let count = Double(sampleCount)
            let mean = sum / count
            let variance = max(.zero, sumOfSquares / count - mean * mean)
            let acRMS = variance.squareRoot() / AudioLevelMath.int16FullScale
            emit(Float(acRMS))
            sum = .zero
            sumOfSquares = .zero
            sampleCount = .zero
        }
    }
}

final class AudioLevelMeter: Sendable {
    static let defaultCapacity = 20
    private static let minimumCapacity = 1

    private struct State {
        var levels: [Float]
        var nextIndex = Int.zero
        var scale = AdaptiveLevelScale()
    }

    let capacity: Int
    private let state: Mutex<State>

    init(capacity: Int = AudioLevelMeter.defaultCapacity) {
        let resolved = max(capacity, Self.minimumCapacity)
        self.capacity = resolved
        state = Mutex(State(levels: Array(repeating: AudioLevelMath.levelRange.lowerBound, count: resolved)))
    }

    func push(acRMS: Float) {
        state.withLock { state in
            state.levels[state.nextIndex] = state.scale.level(acRMS: acRMS)
            state.nextIndex = (state.nextIndex + 1) % capacity
        }
    }

    // Oldest first, newest last; slots never written stay zero at the oldest end.
    func snapshot() -> [Float] {
        state.withLock { state in
            Array(state.levels[state.nextIndex...] + state.levels[..<state.nextIndex])
        }
    }

    // Clears only the bars; the scale stays calibrated because the same microphone is normally reused.
    func reset() {
        state.withLock { state in
            state.levels = Array(repeating: AudioLevelMath.levelRange.lowerBound, count: capacity)
            state.nextIndex = .zero
        }
    }
}
