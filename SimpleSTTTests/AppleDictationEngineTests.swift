import AVFoundation
import Foundation
import Testing
@testable import SimpleSTT

struct AppleDictationEngineTests {
    private static let sampleRate = AudioRecorder.targetSampleRate
    private static let samples: [Int16] = [0, 1, -1, 12_345, .max, .min]

    private static func littleEndianPCM(_ samples: [Int16]) -> Data {
        var data = Data()
        for sample in samples {
            withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    private static func values(of buffer: AVAudioPCMBuffer) throws -> [Int16] {
        let channels = try #require(buffer.int16ChannelData)
        return Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
    }

    @Test func bufferHasOneFramePerSampleInExpectedFormat() throws {
        let pcm = Self.littleEndianPCM(Self.samples)
        let buffer = try #require(AppleDictationEngine.makeBuffer(pcm: pcm, sampleRate: Self.sampleRate))

        #expect(Int(buffer.frameLength) == Self.samples.count)
        #expect(buffer.format.commonFormat == .pcmFormatInt16)
        #expect(buffer.format.sampleRate == Self.sampleRate)
        #expect(buffer.format.channelCount == 1)
        #expect(buffer.format.isInterleaved)
    }

    @Test func bufferPreservesSampleValues() throws {
        let pcm = Self.littleEndianPCM(Self.samples)
        let buffer = try #require(AppleDictationEngine.makeBuffer(pcm: pcm, sampleRate: Self.sampleRate))

        #expect(try Self.values(of: buffer) == Self.samples)
    }

    @Test func trailingOddByteIsDropped() throws {
        let pcm = Self.littleEndianPCM(Self.samples) + Data([0x7F])
        let buffer = try #require(AppleDictationEngine.makeBuffer(pcm: pcm, sampleRate: Self.sampleRate))

        #expect(Int(buffer.frameLength) == Self.samples.count)
        #expect(try Self.values(of: buffer) == Self.samples)
    }

    @Test(arguments: [Data(), Data([0x01])])
    func inputWithoutWholeSampleGivesNil(pcm: Data) {
        #expect(AppleDictationEngine.makeBuffer(pcm: pcm, sampleRate: Self.sampleRate) == nil)
    }

    private static let installed = [Locale(identifier: "tr_TR"), Locale(identifier: "en_US")]

    @Test(arguments: ["en_US", "en-US", "tr_TR", "tr-TR"])
    func installedLocaleIsFoundRegardlessOfSeparator(identifier: String) {
        #expect(AppleDictationEngine.isInstalled(Locale(identifier: identifier), in: Self.installed))
    }

    @Test(arguments: ["en_GB", "de_DE", "en"])
    func otherLocaleIsNotInstalled(identifier: String) {
        #expect(!AppleDictationEngine.isInstalled(Locale(identifier: identifier), in: Self.installed))
    }

    @Test func nothingIsInstalledInEmptyList() {
        #expect(!AppleDictationEngine.isInstalled(Locale(identifier: "en_US"), in: []))
    }

    private static func pcmByteCount(seconds: Double) -> Int {
        Int(seconds * sampleRate) * AppleDictationEngine.bytesPerSample
    }

    @Test func zeroLengthAudioGetsMinimumTimeout() {
        let limit = AppleDictationEngine.analysisTimeout(pcmByteCount: 0, sampleRate: Self.sampleRate)
        #expect(limit == AppleDictationEngine.minimumAnalysisTimeout)
    }

    @Test func zeroSampleRateGetsMinimumTimeout() {
        let limit = AppleDictationEngine.analysisTimeout(
            pcmByteCount: Self.pcmByteCount(seconds: 5.0),
            sampleRate: 0
        )
        #expect(limit == AppleDictationEngine.minimumAnalysisTimeout)
    }

    @Test(arguments: [5.0, 600.0])
    func timeoutGrowsWithAudioDuration(seconds: Double) {
        let limit = AppleDictationEngine.analysisTimeout(
            pcmByteCount: Self.pcmByteCount(seconds: seconds),
            sampleRate: Self.sampleRate
        )
        let expected = AppleDictationEngine.minimumAnalysisTimeout
            + .seconds(seconds * AppleDictationEngine.analysisTimeoutPerAudioSecond)
        #expect(limit == expected)
    }
}
