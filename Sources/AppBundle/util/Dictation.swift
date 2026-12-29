import AppKit
import AVFoundation
import Carbon
import CoreAudio
import HotKey
import Speech
import SwiftUI

@MainActor
final class Dictation {
    static let shared = Dictation()
    private var shortcut: HotKey?
    private var authorizing = false
    private var pressedAt: ContinuousClock.Instant?
    private var tappedAt: ContinuousClock.Instant?
    private var continuous = false
    private var inserted = false
    private var lastField: AXUIElement?
    private var skipped = false
    private var timer: Task<Void, Never>?
    private var elapsed: Duration = .zero
    private var runningSince: ContinuousClock.Instant?
    private var language = ""
    private var preview = ""
    private var previewField: AXUIElement?
    private var recovery: (text: String, field: AXUIElement)?
    private let meter = DictationMeter()
    private var session: UUID?
    private var initialField: AXUIElement?
    private var engine: AVAudioEngine?
    private var microphone: (id: AudioDeviceID, name: String, checked: ContinuousClock.Instant)?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var transcription: Task<Void, Never>?
    private var finishInput: (() -> Void)?
    private var timeout: Task<Void, Never>?
    private lazy var panel = NSPanelHud()
    private var host: NSHostingView<DictationHUD>?

    func bind(enabled: Bool, bindings: [String: HotkeyBinding] = [:]) {
        if !enabled {
            shortcut?.isPaused = true
            shortcut = nil
            if host != nil { hideHUD() }
            pressedAt = nil
            tappedAt = nil
            cancel()
        } else if shortcut == nil, let (flags, code) = config.shortcuts.resolved(.dictation, unlessBound: bindings) {
            shortcut = HotKey(key: code, modifiers: flags, keyDownHandler: { Dictation.shared.press() }, keyUpHandler: { Dictation.shared.keyUp() })
        }
    }

    private func show(_ message: String, briefly: Bool = false) {
        let text = InterfaceStrings.text(message)
        present(.notice(text, recoverable: recovery != nil), duration: briefly ? (recovery == nil ? 4 : 30) : nil)
    }

    private func present(_ content: DictationHUD.Content, duration: TimeInterval? = nil) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let view = DictationHUD(content: content, availableWidth: max(200, screen.width - 48)) { [weak self] in self?.togglePause() }
        let host = self.host ?? NSHostingView(rootView: view)
        if self.host == nil { self.host = host; panel.contentView = host }
        if host.rootView.content != content || host.rootView.availableWidth != view.availableWidth { host.rootView = view }
        let size = host.fittingSize
        let frame = panel.topFrame(size: size, screen: screen)
        panel.present(at: frame, interactive: content.interactive, for: duration) { [weak self] in self?.hideHUD() }
    }

    private func hideHUD() {
        panel.dismissHUD()
        panel.contentView = nil
        host = nil
        recovery = nil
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
        guard pressedAt == nil, !authorizing else { return }
        if session != nil {
            if continuous { release() }
            return
        }
        if recovery != nil { hideHUD() }
        pressedAt = .now
        let doubleTap = tappedAt.map { $0.duration(to: .now) < .milliseconds(450) } ?? false
        tappedAt = nil
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { return authorize() }
        let settings = config.dictation
        let locale = settings.speechLocale()
        language = locale.identifier(.bcp47)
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
        continuous = doubleTap
        initialField = continuous ? nil : Self.destination()?.1
        if continuous { show("Starting continuous dictation…") }
        transcription = Task {
            do {
                if #available(macOS 26, *), let local = try await LocalSpeech.make(locale: locale, format: format) {
                    guard session == id else { return }
                    local.installTap(input, meter: meter)
                    finishInput = { local.finish() }
                    startRecording(engine)
                    guard session == id else { return }
                    let update: @MainActor (String) -> Void = { self.updatePreview($0, id) }
                    if continuous {
                        _ = try await local.transcript(onPreview: update, onSegment: { self.append($0, id) })
                        complete(id, target, nil, nil)
                    } else {
                        let text = try await local.transcript(onPreview: update)
                        complete(id, target, text, nil)
                    }
                } else if session == id, continuous {
                    complete(id, target, nil, "Continuous dictation requires a local macOS 26+ speech model for \(locale.identifier).")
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
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        self.request = request
        Self.installTap(engine.inputNode, engine.inputNode.outputFormat(forBus: 0), request, meter)
        recognition = recognizer.recognitionTask(with: request) { @Sendable result, error in
            let text = result?.bestTranscription.formattedString
            if result?.isFinal == false, let text, error == nil {
                Task { @MainActor in self.updatePreview(text, id) }
                return
            }
            let failure = error?.localizedDescription
            let final = result?.isFinal == true ? text : nil
            guard final != nil || failure != nil else { return }
            Task { @MainActor in self.complete(id, target, final, failure) }
        }
        startRecording(engine)
    }

    private func complete(_ id: UUID, _ target: NSRunningApplication, _ text: String?, _ failure: String?) {
        guard session == id else { return }
        let field = initialField
        let delivered = continuous && inserted
        let missed = skipped
        cancel()
        if missed, failure == nil {
            show("Skipped text — no safe input field.", briefly: true)
            return
        }
        if delivered {
            if let failure { show(failure, briefly: true) }
            return
        }
        guard let text, !text.isEmpty else {
            show(failure ?? "No speech detected.", briefly: true)
            return
        }
        // Short dictation must pass the same secure-input and editability
        // checks as continuous dictation, both before and after recognition.
        guard target.isActive, let (pid, current) = Self.destination(), pid == target.processIdentifier,
              Self.sameField(field, current) else {
            show("Focus changed — dictation discarded.", briefly: true)
            return
        }
        Self.insert(text, pid: target.processIdentifier)
    }

    private func startRecording(_ engine: AVAudioEngine) {
        self.engine = engine
        do {
            try engine.start()
            if let session { monitor(session) }
            if continuous { return }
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
    nonisolated private static func installTap(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ request: SFSpeechAudioBufferRecognitionRequest, _ meter: DictationMeter) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            meter.update(buffer)
            request.append(buffer)
        }
    }

    private func keyUp() {
        defer { pressedAt = nil }
        guard session != nil, !continuous, let pressedAt else { return }
        if pressedAt.duration(to: .now) < .milliseconds(250) {
            cancel()
            tappedAt = .now
        } else {
            release()
        }
    }

    private func monitor(_ id: UUID) {
        runningSince = .now
        timer = Task {
            while !Task.isCancelled, session == id, engine != nil {
                showElapsed()
                try? await Task.sleep(for: .milliseconds(runningSince == nil ? 1000 : 250))
            }
        }
    }

    // Resolve human-readable input names off the audio tap thread without
    // starting another capture session.
    private func microphoneName() -> String {
        guard let engine else { return microphone?.name ?? InterfaceStrings.text("Microphone") }
        let id = Self.inputDeviceID(engine.inputNode)
        if let microphone, microphone.id == id, microphone.checked.duration(to: .now) < .seconds(2) {
            return microphone.name
        }
        // Voice processing can expose an internal aggregate rather than the
        // microphone selected in Sound settings. Its ID can survive a route change.
        var inputName: String?
        if #available(macOS 15, *), id != kAudioObjectUnknown {
            let device = AudioHardwareDevice(id: id)
            if (try? device.transportType) != kAudioDeviceTransportTypeAggregate,
               let uid = try? device.uid {
                inputName = AVCaptureDevice(uniqueID: uid)?.localizedName
            }
        }
        let label = Self.displayName(inputName) ?? Self.displayName(AVCaptureDevice.default(for: .audio)?.localizedName)
            ?? InterfaceStrings.text("Microphone")
        microphone = (id, label, .now)
        return label
    }

    nonisolated static func displayName(_ name: String?) -> String? {
        guard let value = name?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        let lower = value.lowercased()
        guard !lower.hasPrefix("com.apple."), !lower.contains("defaultdeviceaggregate"),
              !lower.hasPrefix("applehdaengine"), !lower.hasPrefix("0x"),
              value.range(of: #"(?i)[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}|^[a-f0-9]{16,}$"#, options: .regularExpression) == nil
        else { return nil }
        return value
    }

    private static func inputDeviceID(_ input: AVAudioInputNode) -> AudioDeviceID {
        #if compiler(>=6.4)
        if #available(macOS 27, *) { return input.withAUAudioUnit { $0.deviceID } }
        #endif
        return input.auAudioUnit.deviceID
    }

    private func showElapsed() {
        let seconds = (elapsed + (runningSince?.duration(to: .now) ?? .zero)).components.seconds
        let time = unsafe String(format: "%02lld:%02lld:%02lld", seconds / 3600, seconds / 60 % 60, seconds % 60)
        let paused = runningSince == nil
        let app = NSWorkspace.shared.frontmostApplication?.localizedName ?? "—"
        let canPreview = !paused && !preview.isEmpty && Self.sameField(previewField, Self.destination()?.1)
        let text = canPreview ? Self.singleLine(String(preview.suffix(80))) : ""
        present(.recording(time: time, language: language, app: app, microphone: microphoneName(), preview: text, level: paused ? 0 : meter.read(),
                           paused: paused, skipped: skipped, continuous: continuous))
    }

    private func updatePreview(_ text: String, _ id: UUID) {
        guard session == id else { return }
        guard !text.isEmpty, let (_, field) = Self.destination(), continuous || field == initialField else {
            preview = ""
            previewField = nil
            return
        }
        preview = text
        previewField = field
    }

    private func togglePause() {
        if let recovery {
            self.recovery = nil
            guard let (pid, field) = Self.destination(), field == recovery.field else {
                show("Focus changed — draft discarded.", briefly: true)
                return
            }
            Self.insert(recovery.text, pid: pid)
            hideHUD()
            return
        }
        guard continuous, let engine else { return }
        if let runningSince {
            engine.pause()
            elapsed += runningSince.duration(to: .now)
            self.runningSince = nil
        } else {
            do { try engine.start() } catch {
                cancel()
                show(error.localizedDescription, briefly: true)
                return
            }
            runningSince = .now
        }
        showElapsed()
    }

    nonisolated static func sameField<Field: Equatable>(_ original: Field?, _ current: Field?) -> Bool {
        guard let original, let current else { return false }
        return original == current
    }

    nonisolated static func acceptsText(role: String, subrole: String?, editable: Bool?, protected: Bool,
                                        secureInput: Bool, bundleID: String?) -> Bool {
        guard !secureInput, !protected, subrole != kAXSecureTextFieldSubrole else { return false }
        if let editable { return editable }
        if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) { return true }
        // Terminal surfaces may be custom accessibility groups rather than editors.
        return role == kAXGroupRole && ["com.superlogical.rex", "com.mitchellh.ghostty", "com.googlecode.iterm2", "com.apple.Terminal"].contains(bundleID ?? "")
    }

    private static func destination() -> (pid_t, AXUIElement)? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        guard let field = focusedField(pid) else { return nil }
        func attribute(_ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard unsafe AXUIElementCopyAttributeValue(field, name as CFString, &value) == .success else { return nil }
            return value
        }
        guard let role = attribute(kAXRoleAttribute) as? String,
              acceptsText(role: role, subrole: attribute(kAXSubroleAttribute) as? String,
                          editable: attribute("AXEditable") as? Bool,
                          protected: attribute("AXProtectedContent") as? Bool == true,
                          secureInput: IsSecureEventInputEnabled(), bundleID: app.bundleIdentifier),
              app.isActive, focusedField(pid) == field else { return nil }
        return (pid, field)
    }

    private func append(_ segment: String, _ id: UUID) {
        guard session == id, !segment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // Resolve at delivery time, including the final segment after the stop key.
        guard let (pid, field) = Self.destination() else {
            lastField = nil
            skipped = true
            if engine != nil { showElapsed() }
            return
        }
        let text = Self.segmentText(segment, afterText: lastField == field)
        Self.insert(text, pid: pid)
        lastField = field
        skipped = false
        inserted = true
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
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled {
                let text = preview
                let field = previewField
                cancel()
                if let field, !text.isEmpty, Self.destination()?.1 == field {
                    recovery = (text, field)
                    show("Timeout · Unconfirmed: " + String(Self.singleLine(text).suffix(50)), briefly: true)
                } else {
                    show("Speech recognition timed out.", briefly: true)
                }
            }
        }
    }

    private func stopAudio() {
        guard let engine else { return }
        timer?.cancel()
        timer = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        microphone = nil
        finishInput?()
        request?.endAudio()
        request = nil
    }

    func cancel() {
        guard session != nil else { return }
        session = nil
        initialField = nil
        preview = ""
        previewField = nil
        lastField = nil
        skipped = false
        continuous = false
        inserted = false
        elapsed = .zero
        runningSince = nil
        timeout?.cancel()
        stopAudio()
        finishInput = nil
        transcription?.cancel()
        transcription = nil
        recognition?.cancel()
        recognition = nil
        hideHUD()
    }

    private static func focusedField(_ pid: pid_t) -> AXUIElement? {
        var value: CFTypeRef?
        guard unsafe AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    nonisolated static func segmentText(_ segment: String, afterText: Bool) -> String {
        let text = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return "" }
        return afterText && !first.isPunctuation ? " " + text : text
    }

    // Never send line breaks, escape sequences or other controls to a shell.
    nonisolated static func singleLine(_ text: String) -> String {
        text.components(separatedBy: CharacterSet.controlCharacters.union(.newlines)).joined(separator: " ")
    }

    // Send Unicode keystrokes to the selected app without touching the pasteboard.
    private static func insert(_ text: String, pid: pid_t) {
        for scalar in singleLine(text).unicodeScalars {
            guard !IsSecureEventInputEnabled() else { return }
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
