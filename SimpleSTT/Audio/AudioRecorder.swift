import AVFoundation
import Foundation
import Synchronization

enum AudioRecorderError: LocalizedError {
    case microphoneUnavailable
    case converterUnavailable
    case notRecording

    var errorDescription: String? {
        switch self {
        case .microphoneUnavailable:
            "No usable microphone was found."
        case .converterUnavailable:
            "The microphone audio format is not supported."
        case .notRecording:
            "No recording is in progress."
        }
    }
}

final class AudioRecorder: AudioRecording {
    static let targetSampleRate: Double = 16_000
    static let targetChannelCount: AVAudioChannelCount = 1
    static let tapBufferSize: AVAudioFrameCount = 1_024
    static let inputBus: AVAudioNodeBus = 0

    private let levelMeter: AudioLevelMeter
    private var engine: AVAudioEngine?
    private var capture: CaptureBuffer?

    init(levelMeter: AudioLevelMeter) {
        self.levelMeter = levelMeter
    }

    func start() throws {
        cancel()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: Self.inputBus)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.microphoneUnavailable
        }
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Self.targetSampleRate,
            channels: Self.targetChannelCount,
            interleaved: true
        ),
            let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else {
            throw AudioRecorderError.converterUnavailable
        }

        levelMeter.reset()
        let capture = CaptureBuffer(converter: converter, outputFormat: outputFormat, levelMeter: levelMeter)
        input.installTap(onBus: Self.inputBus, bufferSize: Self.tapBufferSize, format: inputFormat, block: Self.makeTapBlock(capture))
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: Self.inputBus)
            throw error
        }
        self.engine = engine
        self.capture = capture
    }

    func stop() throws -> Data {
        guard let capture else { throw AudioRecorderError.notRecording }
        tearDownEngine()
        self.capture = nil
        capture.flush()
        return WAVEncoder.encode(pcm: capture.takePCM(), sampleRate: UInt32(Self.targetSampleRate))
    }

    func cancel() {
        tearDownEngine()
        capture = nil
    }

    private func tearDownEngine() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: Self.inputBus)
        engine.stop()
        self.engine = nil
    }

    // Built in a nonisolated static context so the realtime tap closure never inherits actor isolation.
    private nonisolated static func makeTapBlock(_ capture: CaptureBuffer) -> AVAudioNodeTapBlock {
        { buffer, _ in capture.convert(buffer) }
    }
}

// Every converter use and PCM access happens under `state`, and no conversion runs after flush() sets isFinished.
private final class CaptureBuffer: @unchecked Sendable {
    private static let frameCapacityPadding: AVAudioFrameCount = 64
    private static let flushFrameCapacity: AVAudioFrameCount = 4_096

    private struct State {
        var pcm = Data()
        var isFinished = false
        var windower = LevelWindower()
    }

    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let levelMeter: AudioLevelMeter
    private let state = Mutex(State())

    init(converter: AVAudioConverter, outputFormat: AVAudioFormat, levelMeter: AudioLevelMeter) {
        self.converter = converter
        self.outputFormat = outputFormat
        self.levelMeter = levelMeter
    }

    func convert(_ buffer: AVAudioPCMBuffer) {
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + Self.frameCapacityPadding

        state.withLock { state in
            guard !state.isFinished,
                  let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity)
            else { return }

            let supplied = InputOnce(buffer)
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                supplied.next(status)
            }
            append(output, to: &state.pcm)
            publishLevels(of: output, windower: &state.windower)
        }
    }

    func flush() {
        state.withLock { state in
            guard !state.isFinished else { return }
            state.isFinished = true
            while true {
                guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: Self.flushFrameCapacity) else { return }
                var error: NSError?
                let status = converter.convert(to: output, error: &error) { _, status in
                    status.pointee = .endOfStream
                    return nil
                }
                append(output, to: &state.pcm)
                guard status == .haveData, output.frameLength > 0 else { return }
            }
        }
    }

    func takePCM() -> Data {
        state.withLock { state in
            let result = state.pcm
            state.pcm = Data()
            return result
        }
    }

    private func publishLevels(of output: AVAudioPCMBuffer, windower: inout LevelWindower) {
        guard output.frameLength > 0, let samples = output.int16ChannelData else { return }
        let window = UnsafeBufferPointer(start: samples[0], count: Int(output.frameLength))
        windower.consume(window) { levelMeter.push($0) }
    }

    private func append(_ output: AVAudioPCMBuffer, to pcm: inout Data) {
        guard output.frameLength > 0, let samples = output.int16ChannelData else { return }
        let byteCount = Int(output.frameLength) * Int(outputFormat.channelCount) * MemoryLayout<Int16>.size
        let chunk = Data(bytes: samples[0], count: byteCount)
        pcm.append(chunk)
    }
}

private final class InputOnce: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        guard let buffer else {
            status.pointee = .noDataNow
            return nil
        }
        self.buffer = nil
        status.pointee = .haveData
        return buffer
    }
}
