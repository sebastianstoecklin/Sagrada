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
    @Published var hudTop: Bool { didSet { defaults.set(hudTop, forKey: "workspaceHUDTop") } }
    @Published var hudDuration: Double { didSet { defaults.set(hudDuration, forKey: "workspaceHUDDuration") } }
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
    private let draft = SettingsDraft()

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        // Initialize wrappers directly; property observers must not re-enter shared.
        _memory = Published(initialValue: d.object(forKey: "rememberWindows") as? Bool ?? true)
        _stableTabs = Published(initialValue: d.object(forKey: "stableTabs") as? Bool ?? true)
        _hud = Published(initialValue: d.object(forKey: "workspaceHUD") as? Bool ?? true)
        _hudTop = Published(initialValue: d.bool(forKey: "workspaceHUDTop"))
        _hudDuration = Published(initialValue: min(3, max(0.5, d.object(forKey: "workspaceHUDDuration") as? Double ?? 1.0)))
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
        if !draft.dirty { draft.load() }
        if window == nil {
            let root = WorkspaceSettings(settings: self, draft: draft)
            let panel = NSWindow(contentViewController: NSHostingController(rootView: root))
            panel.title = "Sagrada"
            panel.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            panel.titlebarAppearsTransparent = true
            panel.toolbarStyle = .unified
            panel.isReleasedWhenClosed = false
            panel.setContentSize(NSSize(width: 940, height: 660))
            panel.center()
            panel.setFrameAutosaveName("SagradaPreferences")
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

extension View {
    @ViewBuilder func sagradaGlass<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape).overlay(shape.stroke(.white.opacity(0.18), lineWidth: 0.75))
        }
    }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", appearance = "Appearance", workspaces = "Workspaces", layout = "Layout", input = "Mouse & Trackpad", shortcuts = "Shortcuts", speech = "Dictation", tools = "Utilities", tasks = "Tasks", rules = "Window Rules", advanced = "Configuration"
    var id: String { rawValue }
    var symbol: String {
        switch self {
            case .general: "gearshape.fill"
            case .appearance: "paintpalette.fill"
            case .workspaces: "square.grid.2x2.fill"
            case .layout: "rectangle.split.3x1.fill"
            case .input: "hand.draw.fill"
            case .shortcuts: "keyboard.fill"
            case .speech: "waveform"
            case .tools: "wrench.and.screwdriver.fill"
            case .tasks: "clock.fill"
            case .rules: "line.3.horizontal.decrease.circle.fill"
            case .advanced: "chevron.left.forwardslash.chevron.right"
        }
    }
    var tint: Color {
        switch self {
            case .general, .advanced: .gray
            case .appearance, .rules: .purple
            case .layout, .input: .indigo
            case .tasks, .tools: .orange
            case .speech: .pink
            case .workspaces, .shortcuts: .blue
        }
    }
}

@MainActor struct WorkspaceSettings: View {
    @ObservedObject var settings: WorkspacePreferences
    @ObservedObject var draft: SettingsDraft
    @State private var page: SettingsPage? = .general
    @State private var discard = false
    private var current: SettingsPage { page ?? .general }

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sagrada").font(.title3.bold())
                        Text("Version \(aeroSpaceAppVersion)").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 10)
                pages("Desktop", [.general, .appearance, .workspaces, .layout, .rules])
                pages("Controls", [.input, .shortcuts, .speech])
                pages("System", [.tools, .tasks, .advanced])
            }.listStyle(.sidebar).navigationSplitViewColumnWidth(min: 190, ideal: 214, max: 260)
        } detail: {
            VStack(spacing: 0) {
                Group {
                    switch current {
                        case .shortcuts: ShortcutSettings(draft: draft)
                        case .advanced: ConfigurationEditor(draft: draft)
                        default: SettingsPane(page: current, settings: settings, draft: draft)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    Image(systemName: draft.dirty ? "circle.fill" : "checkmark.circle.fill").foregroundStyle(draft.dirty ? Color.orange : .secondary).font(.caption)
                    Text(draft.dirty ? "Unsaved configuration" : "Local preferences apply immediately").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Revert") { discard = true }.disabled(!draft.dirty)
                    Button("Apply") { draft.save() }.keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent).disabled(!draft.dirty || draft.saving || draft.file == nil)
                }.padding(.horizontal, 16).padding(.vertical, 10)
                    .sagradaGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 6)
            }.navigationTitle(current.rawValue)
                .background(alignment: .topTrailing) {
                    RadialGradient(colors: [current.tint.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 360)
                        .ignoresSafeArea().allowsHitTesting(false)
                }
        }
        .frame(minWidth: 790, idealWidth: 940, minHeight: 540, idealHeight: 660)
        .confirmationDialog("Discard unsaved TOML edits?", isPresented: $discard) {
            Button("Reload from disk", role: .destructive) { draft.load() }
        }
        .alert("Configuration", isPresented: Binding(get: { draft.problem != nil }, set: { if !$0 { draft.problem = nil } })) {
            Button("OK") { draft.problem = nil }
        } message: { Text(draft.problem ?? "") }
    }

    private func pages(_ name: String, _ items: [SettingsPage]) -> some View {
        Section(name) {
            ForEach(items) { entry in
                Label {
                    Text(entry.rawValue)
                } icon: {
                    Image(systemName: entry.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(entry.tint.gradient, in: RoundedRectangle(cornerRadius: 7))
                }.padding(.vertical, 3).tag(entry)
            }
        }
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
