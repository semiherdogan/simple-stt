import Foundation

// 16-bit little-endian mono PCM.
struct RecordedAudio: Sendable, Equatable {
    let pcm: Data
    let sampleRate: Double
}
