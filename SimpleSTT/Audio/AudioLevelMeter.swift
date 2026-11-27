import Foundation
import Synchronization

enum AudioLevelMath {
    static let windowSampleCount = 320
    // Calibrated to a built-in microphone at normal speaking distance.
    static let floorDecibels: Float = -60
    static let ceilingDecibels: Float = -35
    static let decibelsPerDecade: Float = 20
    static let int16FullScale: Double = 32_768
    static let silentRMS: Float = 0
    static let levelRange: ClosedRange<Float> = 0...1

    static func normalizedLevel(rms: Float) -> Float {
        guard rms > silentRMS else { return levelRange.lowerBound }
        let decibels = decibelsPerDecade * log10(rms)
        let level = (decibels - floorDecibels) / (ceilingDecibels - floorDecibels)
        return min(max(level, levelRange.lowerBound), levelRange.upperBound)
    }
}

// Accumulates squares instead of storing samples, so the audio thread never allocates.
struct LevelWindower {
    private var sumOfSquares: Double = .zero
    private var sampleCount = Int.zero

    mutating func consume(_ samples: UnsafeBufferPointer<Int16>, emit: (Float) -> Void) {
        for sample in samples {
            let value = Double(sample)
            sumOfSquares += value * value
            sampleCount += 1
            guard sampleCount == AudioLevelMath.windowSampleCount else { continue }
            let rms = (sumOfSquares / Double(sampleCount)).squareRoot() / AudioLevelMath.int16FullScale
            emit(AudioLevelMath.normalizedLevel(rms: Float(rms)))
            sumOfSquares = .zero
            sampleCount = .zero
        }
    }
}

final class AudioLevelMeter: Sendable {
    static let defaultCapacity = 20
    private static let minimumCapacity = 1

    private struct Ring {
        var levels: [Float]
        var nextIndex = Int.zero
    }

    let capacity: Int
    private let ring: Mutex<Ring>

    init(capacity: Int = AudioLevelMeter.defaultCapacity) {
        let resolved = max(capacity, Self.minimumCapacity)
        self.capacity = resolved
        ring = Mutex(Ring(levels: Array(repeating: AudioLevelMath.levelRange.lowerBound, count: resolved)))
    }

    func push(_ level: Float) {
        let clamped = min(max(level, AudioLevelMath.levelRange.lowerBound), AudioLevelMath.levelRange.upperBound)
        ring.withLock { ring in
            ring.levels[ring.nextIndex] = clamped
            ring.nextIndex = (ring.nextIndex + 1) % capacity
        }
    }

    // Oldest first, newest last; slots never written stay zero at the oldest end.
    func snapshot() -> [Float] {
        ring.withLock { ring in
            Array(ring.levels[ring.nextIndex...] + ring.levels[..<ring.nextIndex])
        }
    }

    func reset() {
        ring.withLock { ring in
            ring.levels = Array(repeating: AudioLevelMath.levelRange.lowerBound, count: capacity)
            ring.nextIndex = .zero
        }
    }
}
