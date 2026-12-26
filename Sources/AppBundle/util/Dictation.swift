import AppKit
import AVFoundation
import HotKey
import Speech

@MainActor
final class Dictation {
    static let shared = Dictation()
    private var shortcut: HotKey?
    private var authorizing = false
    private var session: UUID?
    private var initialField: AXUIElement?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var transcription: Task<Void, Never>?
    private var finishInput: (() -> Void)?
    private var timeout: Task<Void, Never>?
    private var hidePanel: Task<Void, Never>?
    private let label = NSTextField(labelWithString: "")
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView?.addSubview(label)
        return panel
    }()

    func bind(enabled: Bool, bindings: [String: HotkeyBinding] = [:]) {
        if !enabled {
            shortcut?.isPaused = true
            shortcut = nil
            cancel()
        } else if shortcut == nil, let (flags, code) = config.shortcuts.resolved(.dictation, unlessBound: bindings) {
            shortcut = HotKey(key: code, modifiers: flags, keyDownHandler: { Dictation.shared.press() }, keyUpHandler: { Dictation.shared.release() })
        }
    }

    private func show(_ message: String, briefly: Bool = false) {
        hidePanel?.cancel()
        label.stringValue = message
        label.sizeToFit()
        label.setFrameOrigin(NSPoint(x: 14, y: 10))
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let width = label.frame.width + 28
        panel.setFrame(NSRect(x: screen.midX - width / 2, y: screen.minY + 45, width: width, height: label.frame.height + 20), display: true)
        panel.orderFrontRegardless()
        if briefly {
            hidePanel = Task {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { panel.orderOut(nil) }
            }
        }
    }

    private func authorize() {
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil,
              Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
            show("Dictation requires the Sagrada app bundle.", briefly: true)
            return
        }
        authorizing = true
        Task {
            defer { authorizing = false }
            let microphone = await AVCaptureDevice.requestAccess(for: .audio)
            guard microphone else {
                show("Allow Microphone access in Privacy & Security.", briefly: true)
                return
            }
            let speech = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { @Sendable status in continuation.resume(returning: status == .authorized) }
            }
            show(speech ? "Ready — hold the dictation shortcut again." : "Allow Speech Recognition in Privacy & Security.", briefly: true)
        }
    }

    private func press() {
        guard session == nil, !authorizing else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { return authorize() }
        let settings = config.dictation
        let locale = settings.speechLocale()
        guard let target = NSWorkspace.shared.frontmostApplication else { return }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            show("No microphone available.", briefly: true)
            return
        }
        let id = UUID()
        session = id
        initialField = Self.focusedField(target.processIdentifier)
        transcription = Task {
            do {
                if #available(macOS 26, *), let local = try await LocalSpeech.make(locale: locale, format: format) {
                    guard session == id else { return }
                    local.installTap(input)
                    finishInput = { local.finish() }
                    startRecording(engine)
                    guard session == id else { return }
                    let text = try await local.transcript()
                    complete(id, target, text, nil)
                } else if session == id {
                    startLegacy(engine, locale, settings, id, target)
                }
            } catch {
                complete(id, target, nil, error.localizedDescription)
            }
        }
    }

    private func startLegacy(_ engine: AVAudioEngine, _ locale: Locale, _ settings: DictationConfig, _ id: UUID, _ target: NSRunningApplication) {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            complete(id, target, nil, "Apple Speech unavailable for \(locale.identifier).")
            return
        }
        guard !settings.onDeviceOnly || recognizer.supportsOnDeviceRecognition else {
            complete(id, target, nil, "No local model for \(locale.identifier(.bcp47)). Check [dictation] language.")
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = settings.onDeviceOnly
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        self.request = request
        Self.installTap(engine.inputNode, engine.inputNode.outputFormat(forBus: 0), request)
        recognition = recognizer.recognitionTask(with: request) { @Sendable result, error in
            let text = result?.isFinal == true ? result?.bestTranscription.formattedString : nil
            let failure = error?.localizedDescription
            guard text != nil || failure != nil else { return }
            Task { @MainActor in self.complete(id, target, text, failure) }
        }
        startRecording(engine)
    }

    private func complete(_ id: UUID, _ target: NSRunningApplication, _ text: String?, _ failure: String?) {
        guard session == id else { return }
        let field = initialField
        cancel()
        guard let text, !text.isEmpty else {
            show(failure ?? "No speech detected.", briefly: true)
            return
        }
        guard target.isActive, field == Self.focusedField(target.processIdentifier) else {
            show("Focus changed — dictation discarded.", briefly: true)
            return
        }
        Self.insert(text, pid: target.processIdentifier)
    }

    private func startRecording(_ engine: AVAudioEngine) {
        self.engine = engine
        do {
            try engine.start()
            show("●  Listening…")
            timeout = Task {
                try? await Task.sleep(for: .seconds(55))
                if !Task.isCancelled { release() }
            }
        } catch {
            cancel()
            show(error.localizedDescription, briefly: true)
        }
    }

    // Audio taps run on an audio thread, not the main actor.
    nonisolated private static func installTap(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private func release() {
        guard engine != nil else {
            if finishInput == nil && recognition == nil { cancel() }
            return
        }
        stopAudio()
        show("Transcribing…")
        timeout?.cancel()
        timeout = Task {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled {
                cancel()
                show("Speech recognition timed out.", briefly: true)
            }
        }
    }

    private func stopAudio() {
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        finishInput?()
        request?.endAudio()
        request = nil
    }

    func cancel() {
        guard session != nil else { return }
        session = nil
        initialField = nil
        timeout?.cancel()
        stopAudio()
        finishInput = nil
        transcription?.cancel()
        transcription = nil
        recognition?.cancel()
        recognition = nil
        panel.orderOut(nil)
    }

    private static func focusedField(_ pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        guard unsafe AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    // Send Unicode keystrokes to the original app without touching the pasteboard.
    private static func insert(_ text: String, pid: pid_t) {
        for scalar in text.unicodeScalars {
            let units = Array(scalar.utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                unsafe event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event.postToPid(pid)
            }
        }
    }
}
