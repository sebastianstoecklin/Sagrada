import AppKit
import Common
import SwiftUI

@MainActor
final class WorkspacePreferences: ObservableObject {
    static let shared = WorkspacePreferences()
    private let defaults: UserDefaults
    @Published var memory: Bool { didSet {
        defaults.set(memory, forKey: "rememberWindows")
        if memory { WindowJournal.shared.scheduleSnapshot() } else { WindowJournal.shared.forget() }
    } }
    @Published var stableTabs: Bool { didSet { defaults.set(stableTabs, forKey: "stableTabs") } }
    @Published var hud: Bool { didSet { defaults.set(hud, forKey: "workspaceHUD"); WorkspaceOverlays.shared.update() } }
    @Published var swipe: Bool { didSet { defaults.set(swipe, forKey: "workspaceSwipe"); WorkspaceSwipe.shared.enable(swipe) } }
    @Published var reverseSwipe: Bool { didSet { defaults.set(reverseSwipe, forKey: "reverseSwipe") } }
    @Published var skipEmpty: Bool { didSet { defaults.set(skipEmpty, forKey: "skipEmptyWorkspaces") } }
    @Published var scratchKeys: Bool { didSet {
        defaults.set(scratchKeys, forKey: "scratchKeys")
        Task { await activateMode_nonCancellable(activeMode) }
    } }
    @Published var border: Bool? { didSet { save(border, "nativeFocusBorder") } }
    @Published var width: Int? { didSet { save(width, "nativeFocusWidth") } }
    @Published var color: String? { didSet { save(color, "nativeFocusColor") } }
    private var window: NSWindow?

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        // Initialize the wrappers, not their setters: optional @Published fields
        // already contain nil. Their didSet redraws overlays, re-entering shared.
        _memory = Published(initialValue: d.object(forKey: "rememberWindows") as? Bool ?? true)
        _stableTabs = Published(initialValue: d.object(forKey: "stableTabs") as? Bool ?? true)
        _hud = Published(initialValue: d.object(forKey: "workspaceHUD") as? Bool ?? true)
        _swipe = Published(initialValue: d.bool(forKey: "workspaceSwipe"))
        _reverseSwipe = Published(initialValue: d.bool(forKey: "reverseSwipe"))
        _skipEmpty = Published(initialValue: d.object(forKey: "skipEmptyWorkspaces") as? Bool ?? true)
        _scratchKeys = Published(initialValue: d.object(forKey: "scratchKeys") as? Bool ?? true)
        _border = Published(initialValue: d.object(forKey: "nativeFocusBorder") as? Bool)
        _width = Published(initialValue: d.object(forKey: "nativeFocusWidth") as? Int)
        _color = Published(initialValue: d.string(forKey: "nativeFocusColor"))
    }

    private func save(_ value: Any?, _ key: String) {
        defaults.set(value, forKey: key)
        WorkspaceOverlays.shared.update()
    }

    func open() {
        if window == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: WorkspaceSettings(settings: self)))
            panel.title = "Sagrada Settings"
            panel.styleMask = [.titled, .closable, .miniaturizable]
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

@MainActor private struct WorkspaceSettings: View {
    @ObservedObject var settings: WorkspacePreferences
    @ObservedObject private var tray = TrayMenuModel.shared
    @State private var confirmForget = false

    var body: some View {
        TabView {
            Form {
                Section("Windows") {
                    Toggle("Remember workspaces and floating frames", isOn: $settings.memory)
                    Text("Stored on this Mac with app identifiers and title fingerprints, not plain text. Turning this off clears placement memory.").font(.caption).foregroundStyle(.secondary)
                    Button("Forget saved placements…") { confirmForget = true }
                        .confirmationDialog("Forget saved placements?", isPresented: $confirmForget) {
                            Button("Forget", role: .destructive) { WindowJournal.shared.forget() }
                        }
                    Toggle("Keep tile positions on native tab changes", isOn: $settings.stableTabs)
                }
                Section("Recovery") {
                    Text(WindowJournal.shared.error ?? "Before parking windows off screen, Sagrada saves their positions for recovery after a crash.")
                }
                Section("Scratchpad") {
                    Toggle("Enable scratchpad shortcuts", isOn: $settings.scratchKeys)
                    Text("⌃⌥⇧`  Store focused window     ⌃⌥`  Show / hide").font(.callout)
                }
            }.tabItem { Label("General", systemImage: "gearshape") }
            Form {
                Section("Display") {
                    Toggle("Show workspace HUD", isOn: $settings.hud)
                    Button("Preview HUD") { WorkspaceOverlays.shared.showHUD(focus.workspace) }
                    Toggle("Native focus border", isOn: Binding(get: { settings.border ?? config.borders.enabled }, set: { settings.border = $0 }))
                    Stepper("Width: \(settings.width ?? config.borders.width) pt", value: Binding(get: { settings.width ?? config.borders.width }, set: { settings.width = $0 }), in: 0...100)
                    Picker("Color", selection: Binding(get: { settings.color ?? "" }, set: { settings.color = $0.isEmpty ? nil : $0 })) {
                        Text("From TOML").tag("")
                        Text("Blue").tag("0xff499eff")
                        Text("Amber").tag("0xffffad42")
                        Text("Mint").tag("0xff44daba")
                        Text("White").tag("0xffffffff")
                    }
                    Button("Use TOML border settings") { settings.border = nil; settings.width = nil; settings.color = nil }
                }
                Section("Trackpad") {
                    Toggle("Switch workspaces with horizontal swipes", isOn: $settings.swipe)
                    Toggle("Skip empty workspaces", isOn: $settings.skipEmpty).disabled(!settings.swipe)
                    Toggle("Reverse direction", isOn: $settings.reverseSwipe).disabled(!settings.swipe)
                    Text("Swipe horizontally, or hold Control and scroll sideways with two fingers. Disable conflicting gestures in macOS.").font(.caption).foregroundStyle(.secondary)
                }
            }.tabItem { Label("Appearance & Input", systemImage: "hand.draw") }
            Form {
                ForEach(tray.workspaces, id: \.name) { row in
                    Picker(row.name, selection: Binding(get: { row.windowMode }, set: { value in
                        workspaceAction { try await Workspace.get(byName: row.name).setWindowMode(value) }
                    })) {
                        ForEach(WorkspaceWindowMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).disabled(!tray.isEnabled)
                }
            }.tabItem { Label("Workspaces", systemImage: "rectangle.split.3x1") }
        }.formStyle(.grouped).frame(width: 520, height: 480).padding(12)
    }
}

@MainActor struct ScratchpadMenu: View {
    @ObservedObject private var pad = Scratchpad.shared
    var body: some View {
        Menu("Scratchpad") {
            Button("Store Focused Window") { pad.perform(.assign) }
            Button("Show / Hide") { pad.perform(.toggle) }.disabled(pad.slot == nil)
            Button("Return to Original Workspace") { pad.perform(.release) }.disabled(pad.slot == nil)
        }
    }
}
