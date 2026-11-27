import Foundation

enum WAVEncoder {
    static let channelCount: UInt16 = 1
    static let bitsPerSample: UInt16 = 16
    static let pcmFormatTag: UInt16 = 1
    static let headerSize = 44
    static let fmtChunkSize: UInt32 = 16
    static let bitsPerByte: UInt16 = 8
    // RIFF size counts everything after the first 8 bytes (the "RIFF" tag and the size field).
    static let riffHeaderOverhead: UInt32 = 36
    static let riffChunkID = "RIFF"
    static let waveFormatID = "WAVE"
    static let fmtChunkID = "fmt "
    static let dataChunkID = "data"

    static func encode(pcm: Data, sampleRate: UInt32) -> Data {
        let blockAlign = channelCount * bitsPerSample / bitsPerByte
        let byteRate = sampleRate * UInt32(blockAlign)
        let dataSize = UInt32(pcm.count)

        var data = Data(capacity: headerSize + pcm.count)
        data.append(contentsOf: Array(riffChunkID.utf8))
        data.appendLittleEndian(riffHeaderOverhead + dataSize)
        data.append(contentsOf: Array(waveFormatID.utf8))
        data.append(contentsOf: Array(fmtChunkID.utf8))
        data.appendLittleEndian(fmtChunkSize)
        data.appendLittleEndian(pcmFormatTag)
        data.appendLittleEndian(channelCount)
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(byteRate)
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)
        data.append(contentsOf: Array(dataChunkID.utf8))
        data.appendLittleEndian(dataSize)
        data.append(pcm)
        return data
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
