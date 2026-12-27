import AVFoundation
import Accelerate
import os
import Speech

/// Audio taps publish only a scalar. The main actor samples it at HUD cadence.
final class DictationMeter: Sendable {
    private let peak = OSAllocatedUnfairLock(initialState: Float.zero)

    func update(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, let samples = unsafe buffer.floatChannelData?[0] else { return }
        var level: Float = 0
        unsafe vDSP_maxmgv(samples, vDSP_Stride(buffer.stride), &level, vDSP_Length(buffer.frameLength))
        peak.withLock { [level] in $0 = max(level, $0) }
    }

    func read() -> Int {
        let level = peak.withLock { sample in defer { sample = 0 }; return sample }
        return level.isFinite ? Int(min(1, sqrt(max(0, level))) * 8) : 0
    }
}

// SpeechTranscriber uses the installed transcription models, independently of
// the Assistant assets required by SFSpeechRecognizer.
@available(macOS 26, *)
final class LocalSpeech {
    private let transcriber: SpeechTranscriber
    private let converter: AVAudioConverter
    // A stalled recognizer must not retain an hour of microphone buffers.
    private let input = AsyncThrowingStream<AnalyzerInput, Error>.makeStream(bufferingPolicy: .bufferingOldest(256))

    enum SetupError: LocalizedError {
        case format, conversion, backlog

        var errorDescription: String? {
            switch self {
                case .format: "Apple Speech did not provide an audio format."
                case .conversion: "Unable to convert microphone audio for Apple Speech."
                case .backlog: "Speech recognition fell behind. Recording stopped; please restart dictation."
            }
        }
    }

    static func make(locale: Locale, format: AVAudioFormat) async throws -> LocalSpeech? {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == supported.identifier(.bcp47) }) else { return nil }
        let module = SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
        guard let output = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw SetupError.format }
        guard let converter = AVAudioConverter(from: format, to: output) else { throw SetupError.conversion }
        return LocalSpeech(module, converter)
    }

    // Exercise the packaged app's real model and streaming conversion without
    // opening the microphone, starting a second window manager or typing text.
    @MainActor static func check(file: URL) async throws {
        let audio = try AVAudioFile(forReading: file)
        let settings = readConfig(forceConfigUrl: nil).parseConfigResult.config.dictation
        let locale = settings.speechLocale()
        print("UI:", Locale.current.identifier, "System speech:", DictationConfig().speechLocale().identifier, "Configured:", locale.identifier)
        guard let speech = try await make(locale: locale, format: audio.processingFormat) else {
            throw CocoaError(.featureUnsupported)
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 1024) else { throw SetupError.conversion }
        let result = Task { try await speech.transcript() }
        do {
            defer { speech.finish() }
            while audio.framePosition < audio.length {
                try audio.read(into: buffer, frameCount: 1024)
                if buffer.frameLength == 0 { break }
                speech.append(buffer)
                try await Task.sleep(for: .seconds(Double(buffer.frameLength) / audio.processingFormat.sampleRate))
            }
        }
        print(try await result.value)
    }

    private init(_ transcriber: SpeechTranscriber, _ converter: AVAudioConverter) {
        self.transcriber = transcriber
        self.converter = converter
        converter.primeMethod = .none
    }

    func installTap(_ node: AVAudioInputNode, meter: DictationMeter) {
        node.installTap(onBus: 0, bufferSize: 1024, format: converter.inputFormat) { buffer, _ in
            meter.update(buffer)
            self.append(buffer)
        }
    }

    // Called serially by the audio tap. Each yielded buffer owns its audio.
    func append(_ buffer: AVAudioPCMBuffer) {
        let format = converter.outputFormat
        let frames = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 32) else {
            input.continuation.finish(throwing: SetupError.conversion)
            return
        }
        var supplied = false
        var error: NSError?
        let status = unsafe converter.convert(to: output, error: &error) { _, flag in
            unsafe flag.pointee = supplied ? .noDataNow : .haveData
            if supplied { return nil }
            supplied = true
            return buffer
        }
        if status == .error {
            input.continuation.finish(throwing: error ?? CocoaError(.fileReadCorruptFile))
        } else if output.frameLength > 0 {
            if case .dropped = input.continuation.yield(AnalyzerInput(buffer: output)) {
                input.continuation.finish(throwing: SetupError.backlog)
            }
        }
    }

    func finish() { input.continuation.finish() }

    @MainActor func transcript(onPreview: (@MainActor (String) -> Void)? = nil, onSegment: (@MainActor (String) -> Void)? = nil) async throws -> String {
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let results = transcriber.results
        let collector = Task {
            var text = ""
            for try await result in results {
                try Task.checkCancellation()
                let segment = String(result.text.characters)
                if result.isFinal {
                    if let onSegment { onSegment(segment) } else { text += segment }
                    onPreview?(text)
                } else {
                    onPreview?(text + segment)
                }
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        do {
            // Wait for the microphone stream to close before finalizing its last sample.
            return try await withTaskCancellationHandler {
                if let end = try await analyzer.analyzeSequence(input.stream) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()
                    collector.cancel()
                    return ""
                }
                return try await collector.value
            } onCancel: {
                collector.cancel()
                Task { await analyzer.cancelAndFinishNow() }
            }
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}
