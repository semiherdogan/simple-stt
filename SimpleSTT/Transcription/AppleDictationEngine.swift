import AVFoundation
import Foundation
import Speech

struct AppleDictationEngine: TranscriptionEngine {
    static let channelCount: AVAudioChannelCount = 1
    static let sampleFormat = AVAudioCommonFormat.pcmFormatInt16
    static let bytesPerSample = MemoryLayout<Int16>.size
    static let minimumAnalysisTimeout: Duration = .seconds(20)
    static let analysisTimeoutPerAudioSecond = 1.0

    // Only the long dictation preset delivers final results in a one-shot analysis.
    static var preset: DictationTranscriber.Preset { .longDictation }

    let languageIdentifier: String

    init(languageIdentifier: String) {
        self.languageIdentifier = languageIdentifier
    }

    static func installedLocales() async -> [Locale] {
        await DictationTranscriber.installedLocales
    }

    static func systemEquivalentLocale() async -> Locale? {
        await DictationTranscriber.supportedLocale(equivalentTo: .current)
    }

    // BCP 47 form so "en-US" and "en_US" compare equal; Locale equality treats them as different.
    static func isInstalled(_ locale: Locale, in installed: [Locale]) -> Bool {
        let identifier = locale.identifier(.bcp47)
        return installed.contains { $0.identifier(.bcp47) == identifier }
    }

    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionResult {
        let started = Date()
        guard let locale = try await resolveLocale() else { throw TranscriptionError.languageUnsupported }
        // A supported but not installed locale fails later in analysis with an unrelated audio format error.
        guard Self.isInstalled(locale, in: await Self.installedLocales()) else {
            throw TranscriptionError.languageNotInstalled
        }
        let audio = request.audio
        let limit = Self.analysisTimeout(pcmByteCount: audio.pcm.count, sampleRate: audio.sampleRate)

        let text: String
        do {
            // The buffer is not Sendable, so it is built inside the operation instead of crossing into it.
            text = try await withTimeout(limit) {
                guard let buffer = Self.makeBuffer(pcm: audio.pcm, sampleRate: audio.sampleRate) else {
                    throw TranscriptionError.emptyTranscription
                }
                return try await Self.analyze(buffer, locale: locale)
            }
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if error is TimeoutError { throw TranscriptionError.timedOut }
            if error as? TranscriptionError == .emptyTranscription { throw TranscriptionError.emptyTranscription }
            throw TranscriptionError.onDeviceFailed
        }
        try Task.checkCancellation()

        let formatted = try Self.format(text, locale: locale)
        return TranscriptionResult(text: formatted, duration: Date().timeIntervalSince(started))
    }

    static func format(_ text: String, locale: Locale) throws -> String {
        var formatted = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: locale)
        if formatted.hasSuffix("."), !formatted.hasSuffix("..."),
           formatted.range(of: #"\.\h+\.\h+\.\z"#, options: .regularExpression) == nil {
            formatted.removeLast()
            formatted = formatted.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !formatted.isEmpty else { throw TranscriptionError.emptyTranscription }
        return formatted
    }

    static func analysisTimeout(pcmByteCount: Int, sampleRate: Double) -> Duration {
        guard sampleRate > .zero else { return minimumAnalysisTimeout }
        let audioSeconds = Double(pcmByteCount / bytesPerSample) / sampleRate
        return minimumAnalysisTimeout + .seconds(audioSeconds * analysisTimeoutPerAudioSecond)
    }

    static func makeBuffer(pcm: Data, sampleRate: Double) -> AVAudioPCMBuffer? {
        // A trailing odd byte is not a whole sample and is dropped.
        let frameCount = pcm.count / bytesPerSample
        guard frameCount > 0,
              let format = AVAudioFormat(commonFormat: sampleFormat, sampleRate: sampleRate, channels: channelCount, interleaved: true),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let channels = buffer.int16ChannelData
        else { return nil }

        let samples = channels[0]
        pcm.withUnsafeBytes { raw in
            for index in 0..<frameCount {
                let value = raw.loadUnaligned(fromByteOffset: index * bytesPerSample, as: Int16.self)
                samples[index] = Int16(littleEndian: value)
            }
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        return buffer
    }

    private func resolveLocale() async throws -> Locale? {
        let identifier: String
        if languageIdentifier == ShortcutBinding.unsetLanguage {
            guard let suggested = await LanguageOption.suggested() else {
                throw TranscriptionError.languageNotInstalled
            }
            identifier = suggested
        } else {
            identifier = languageIdentifier
        }
        return await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: identifier))
    }

    private static func analyze(_ buffer: AVAudioPCMBuffer, locale: Locale) async throws -> String {
        let transcriber = DictationTranscriber(locale: locale, preset: preset)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        continuation.yield(AnalyzerInput(buffer: buffer))
        continuation.finish()

        let collector = Task { () -> String in
            var text = ""
            for try await result in transcriber.results where result.isFinal {
                text += String(result.text.characters)
            }
            return text
        }

        return try await withTaskCancellationHandler {
            do {
                if let last = try await analyzer.analyzeSequence(stream) {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                let text = try await collector.value
                try Task.checkCancellation()
                return text
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            collector.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}
