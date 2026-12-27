import AppKit
import AVFoundation
import Common
import PrivateApi
import Speech
import SwiftUI

struct UsageSample {
    let uptime: TimeInterval
    let cpu: UInt64
    let bytes: UInt64

    static func current() -> Self {
        let usage = SagradaCurrentUsage()
        return Self(uptime: ProcessInfo.processInfo.systemUptime, cpu: usage.cpuNanoseconds, bytes: usage.footprintBytes)
    }

    func percent(since previous: Self) -> Double? {
        guard uptime > previous.uptime, cpu >= previous.cpu, bytes > 0, previous.bytes > 0 else { return nil }
        return Double(cpu - previous.cpu) / (uptime - previous.uptime) / 10_000_000
    }
}

@MainActor struct SystemStatus: View {
    @ObservedObject var draft: SettingsDraft
    @ObservedObject private var tray = TrayMenuModel.shared
    @State private var sampling = false
    @State private var cpu = "—"
    @State private var memory = "—"
    @State private var windows = 0
    @State private var shortcuts = 0
    @State private var problems = 0
    @State private var copied = false
    @State private var localModel = false

    private var access: Bool { AXIsProcessTrusted() }
    private var microphone: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    private var speech: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }
    private var report: String {
        """
        Sagrada \(aeroSpaceAppVersion) (\(gitShortHash)) · \(ProcessInfo.processInfo.operatingSystemVersionString)
        Enabled: \(tray.isEnabled), Accessibility: \(access), Microphone: \(microphone), Speech: \(speech), Local model: \(localModel)
        CPU: \(cpu), Physical footprint: \(memory)
        Windows: \(windows), Workspaces: \(tray.workspaces.count), Configured mode shortcuts: \(shortcuts)
        Configuration errors: \(problems), Unsaved edits: \(draft.dirty)
        """
    }
    var body: some View {
        Form {
            Section("System status") {
                status("Window management", tray.isEnabled)
                status("Accessibility", access)
                status("Microphone", microphone)
                status("Speech recognition", speech)
                status("Local speech model", localModel)
                status("Configuration", problems == 0)
            }
            Section("Resources") {
                LabeledContent("CPU", value: cpu)
                LabeledContent("Physical memory", value: memory)
                LabeledContent("Managed windows", value: String(windows))
                LabeledContent("Workspaces", value: String(tray.workspaces.count))
                LabeledContent("Shortcuts across modes", value: String(shortcuts))
                Text("One full CPU core is 100%. Sampling runs only while this page is visible.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Diagnostics") {
                HStack {
                    Button(copied ? "Copied" : "Copy diagnostics") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(report, forType: .string)
                    }
                    Button("Open Console…") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Console.app")) }
                    Button("Task logs…") { ScriptManager.shared.showLogs() }
                }
                Text("The report excludes window titles, dictated text, scripts and configuration contents.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
            .onAppear { sampling = !isUnitTest }
            .onChange(of: draft.text) { text in problems = parseConfig(text).errors.count }
            .onDisappear { sampling = false }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { event in
                if let window = event.object as? NSWindow, WorkspacePreferences.shared.owns(window) { sampling = false }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { event in
                if let window = event.object as? NSWindow, WorkspacePreferences.shared.owns(window) { sampling = window.occlusionState.contains(.visible) }
            }
            .task(id: sampling) {
                guard sampling else { return }
                problems = parseConfig(draft.text).errors.count
                let locale = config.dictation.speechLocale()
                if #available(macOS 26, *), let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
                    localModel = await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == supported.identifier(.bcp47) }
                } else { localModel = SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition == true }
                var previous = UsageSample.current()
                while !Task.isCancelled {
                    let next = UsageSample.current()
                    if let percent = next.percent(since: previous), next.uptime - previous.uptime > 0.1 {
                        cpu = percent.formatted(.number.precision(.fractionLength(1))) + " %"
                    }
                    memory = next.bytes > 0 ? ByteCountFormatter.string(fromByteCount: Int64(next.bytes), countStyle: .memory) : "—"
                    windows = MacWindow.allWindows.count
                    shortcuts = config.modes.values.reduce(0) { $0 + $1.bindings.count }
                    previous = next
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
    private func status(_ name: LocalizedStringKey, _ ready: Bool) -> some View {
        HStack {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(ready ? Color.green : .orange)
            Text(name)
            Spacer()
            Text(ready ? "Ready" : "Check").foregroundStyle(.secondary)
        }
    }
}
