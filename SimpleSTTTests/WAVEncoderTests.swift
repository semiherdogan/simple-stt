import Foundation
import Testing
@testable import SimpleSTT

struct WAVEncoderTests {
    private static let sampleRate: UInt32 = 16_000
    private static let pcm = Data([0x01, 0x02, 0x03, 0x04, 0x05, 0x06])

    @Test func headerBytesAndLength() {
        let wav = WAVEncoder.encode(pcm: Self.pcm, sampleRate: Self.sampleRate)

        let expectedHeader: [UInt8] = [
            0x52, 0x49, 0x46, 0x46,  // RIFF
            0x2A, 0x00, 0x00, 0x00,  // chunk size 36 + 6
            0x57, 0x41, 0x56, 0x45,  // WAVE
            0x66, 0x6D, 0x74, 0x20,  // fmt
            0x10, 0x00, 0x00, 0x00,  // fmt chunk size 16
            0x01, 0x00,              // PCM
            0x01, 0x00,              // 1 channel
            0x80, 0x3E, 0x00, 0x00,  // 16000 Hz
            0x00, 0x7D, 0x00, 0x00,  // byte rate 32000
            0x02, 0x00,              // block align 2
            0x10, 0x00,              // 16 bits
            0x64, 0x61, 0x74, 0x61,  // data
            0x06, 0x00, 0x00, 0x00,  // data size 6
        ]

        #expect(wav.count == WAVEncoder.headerSize + Self.pcm.count)
        #expect(Array(wav.prefix(WAVEncoder.headerSize)) == expectedHeader)
        #expect(Data(wav.suffix(Self.pcm.count)) == Self.pcm)
    }

    @Test func emptyInputProducesHeaderOnly() {
        let wav = WAVEncoder.encode(pcm: Data(), sampleRate: Self.sampleRate)
        #expect(wav.count == WAVEncoder.headerSize)
    }
}
