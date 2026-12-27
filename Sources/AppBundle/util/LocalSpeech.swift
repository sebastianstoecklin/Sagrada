import AVFoundation
import Speech

// SpeechTranscriber uses the installed transcription models, independently of
// the Assistant assets required by SFSpeechRecognizer.
@available(macOS 26, *)
final class LocalSpeech {
    private let transcriber: SpeechTranscriber
    private let converter: AVAudioConverter
    private let input = AsyncThrowingStream<AnalyzerInput, Error>.makeStream()

    enum SetupError: LocalizedError {
        case format, conversion

        var errorDescription: String? {
            switch self {
                case .format: "Apple Speech did not provide an audio format."
                case .conversion: "Unable to convert microphone audio for Apple Speech."
            }
        }
    }

    static func make(locale: Locale, format: AVAudioFormat) async throws -> LocalSpeech? {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == supported.identifier(.bcp47) }) else { return nil }
        let module = SpeechTranscriber(locale: supported, preset: .transcription)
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
            }
        }
        print(try await result.value)
    }

    private init(_ transcriber: SpeechTranscriber, _ converter: AVAudioConverter) {
        self.transcriber = transcriber
        self.converter = converter
        converter.primeMethod = .none
    }

    func installTap(_ node: AVAudioInputNode) {
        node.installTap(onBus: 0, bufferSize: 1024, format: converter.inputFormat) { buffer, _ in
            self.append(buffer)
        }
    }

    // Called serially by the audio tap. Each yielded buffer owns its audio.
    func append(_ buffer: AVAudioPCMBuffer) {
        let format = converter.outputFormat
        let frames = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames) + 32) else { return }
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
            input.continuation.yield(AnalyzerInput(buffer: output))
        }
    }

    func finish() { input.continuation.finish() }

    @MainActor func transcript(onSegment: (@MainActor (String) -> Void)? = nil) async throws -> String {
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let results = transcriber.results
        let collector = Task {
            var text = ""
            for try await result in results where result.isFinal {
                try Task.checkCancellation()
                let segment = String(result.text.characters)
                if let onSegment { onSegment(segment) } else { text += segment }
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
