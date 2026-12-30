import AppKit
import Common
import SwiftUI

private final class PreferencesPanel: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let key = event.charactersIgnoringModifiers, key == "w" || key == "q" {
            if attachedSheet == nil { performClose(nil) }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class WorkspacePreferences: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = WorkspacePreferences()
    private let defaults: UserDefaults
    @Published private(set) var memory: Bool
    @Published private(set) var stableTabs: Bool
    @Published private(set) var hud: Bool
    @Published private(set) var hudTop: Bool
    @Published private(set) var hudDuration: Double
    @Published private(set) var swipe: Bool
    @Published private(set) var reverseSwipe: Bool
    @Published private(set) var skipEmpty: Bool
    @Published private(set) var scratchKeys: Bool
    var border: Bool? { defaults.object(forKey: "nativeFocusBorder") as? Bool }
    var width: Int? { defaults.object(forKey: "nativeFocusWidth") as? Int }
    var color: String? { defaults.string(forKey: "nativeFocusColor") }
    private var window: NSWindow?
    private let draft = SettingsDraft()

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        // Initialize wrappers directly; property observers must not re-enter shared.
        _memory = Published(initialValue: d.object(forKey: "rememberWindows") as? Bool ?? true)
        _stableTabs = Published(initialValue: d.object(forKey: "stableTabs") as? Bool ?? true)
        _hud = Published(initialValue: d.object(forKey: "workspaceHUD") as? Bool ?? true)
        _hudTop = Published(initialValue: d.object(forKey: "workspaceHUDTop") as? Bool ?? true)
        _hudDuration = Published(initialValue: min(3, max(0.5, d.object(forKey: "workspaceHUDDuration") as? Double ?? 1.0)))
        _swipe = Published(initialValue: d.bool(forKey: "workspaceSwipe"))
        _reverseSwipe = Published(initialValue: d.bool(forKey: "reverseSwipe"))
        _skipEmpty = Published(initialValue: d.object(forKey: "skipEmptyWorkspaces") as? Bool ?? true)
        _scratchKeys = Published(initialValue: d.object(forKey: "scratchKeys") as? Bool ?? true)
    }

    func apply(_ desktop: DesktopConfig) {
        InterfaceStrings.shared.apply(desktop.interfaceLanguage)
        let legacy = WorkspacePreferences(defaults: defaults)
        let previousMemory = memory, previousSwipe = swipe
        memory = desktop.memory ?? legacy.memory
        stableTabs = desktop.stableTabs ?? legacy.stableTabs
        hud = desktop.hud ?? legacy.hud
        hudTop = desktop.hudTop ?? legacy.hudTop
        hudDuration = desktop.hudMilliseconds.map { Double($0) / 1000 } ?? legacy.hudDuration
        swipe = desktop.swipe ?? legacy.swipe
        reverseSwipe = desktop.reverseSwipe ?? legacy.reverseSwipe
        skipEmpty = desktop.skipEmpty ?? legacy.skipEmpty
        scratchKeys = desktop.scratchKeys ?? legacy.scratchKeys
        if previousMemory != memory {
            if memory { WindowJournal.shared.scheduleSnapshot() } else { WindowJournal.shared.forget() }
        }
        if previousSwipe != swipe { WorkspaceSwipe.shared.enable(swipe) }
        if window?.isVisible == true { draft.refreshFromDisk() }
    }

    var hasOpenWindow: Bool { window != nil }
    func owns(_ candidate: NSWindow) -> Bool { window === candidate }

    func prepareWindow() -> NSWindow {
        if let window { return window }
        let panel: NSWindow = {
            let root = WorkspaceSettings(settings: self, draft: draft)
            let host = NSHostingController(rootView: root)
            host.sizingOptions = []
            let panel = PreferencesPanel(contentViewController: host)
            panel.delegate = self
            panel.title = "Sagrada"
            panel.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            panel.titlebarAppearsTransparent = true
            panel.toolbarStyle = .unified
            panel.isReleasedWhenClosed = false
            panel.setContentSize(NSSize(width: 940, height: 660))
            panel.center()
            return panel
        }()
        window = panel
        return panel
    }

    @Published var ruleWindow: UInt32?
    func createWindowRule() {
        guard !draft.editingSheet, let focused = focus.windowOrNil as? MacWindow else { return }
        ruleWindow = focused.windowId
        open()
    }

    func open() {
        if !draft.dirty { draft.load() } else { draft.refreshFromDisk() }
        let window = prepareWindow()
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        attachIfNeeded()
        _ = SettingsWindow.current?.focusWindow()
        refreshSettingsWindow()
    }

    func attachIfNeeded() {
        guard let window, window.isVisible, !window.isMiniaturized, SettingsWindow.current == nil,
              TrayMenuModel.shared.isEnabled, !serverArgs.isReadOnly, !isUnitTest else { return }
        SettingsWindow.attach(window, to: focus.workspace)
    }

    private func refreshSettingsWindow() {
        guard !isUnitTest, TrayMenuModel.shared.isEnabled, !serverArgs.isReadOnly else { return }
        scheduleCancellableCompleteRefreshSession(.menuBarButton)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        _ = SettingsWindow.current?.focusWindow()
        refreshSettingsWindow()
    }

    func windowDidMove(_ notification: Notification) {
        if isLeftMouseButtonDown, let settings = SettingsWindow.current { _ = WindowDrag.observesMove(of: settings.windowId) }
    }

    func windowDidMiniaturize(_ notification: Notification) { refreshSettingsWindow() }
    func windowDidDeminiaturize(_ notification: Notification) { refreshSettingsWindow() }
    func windowDidEnterFullScreen(_ notification: Notification) { refreshSettingsWindow() }
    func windowDidExitFullScreen(_ notification: Notification) { refreshSettingsWindow() }
    func windowDidEndLiveResize(_ notification: Notification) { refreshSettingsWindow() }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, owns(closing) else { return }
        window = nil
        if let settings = SettingsWindow.current, settings.panel === closing { settings.detach() }
        guard !isUnitTest else { return }
        // Finish AppKit's close transaction before removing the Dock icon.
        Task { @MainActor in
            guard !self.hasOpenWindow else { return }
            NSApp.setActivationPolicy(.accessory)
            self.refreshSettingsWindow()
        }
    }
}

@MainActor public func reopenSettingsIfOpen() {
    if WorkspacePreferences.shared.hasOpenWindow { WorkspacePreferences.shared.open() }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", appearance = "Appearance", workspaces = "Workspaces", input = "Mouse & Trackpad", shortcuts = "Shortcuts", speech = "Dictation", tools = "Utilities", tasks = "Tasks", rules = "Window Rules", advanced = "Configuration", status = "System Status"
    var id: String { rawValue }
    var symbol: String {
        switch self {
            case .general: "gearshape.fill"
            case .appearance: "paintpalette.fill"
            case .workspaces: "square.grid.2x2.fill"
            case .input: "hand.draw.fill"
            case .shortcuts: "keyboard.fill"
            case .speech: "waveform"
            case .tools: "wrench.and.screwdriver.fill"
            case .tasks: "clock.fill"
            case .rules: "line.3.horizontal.decrease.circle.fill"
            case .advanced: "chevron.left.forwardslash.chevron.right"
            case .status: "waveform.path.ecg"
        }
    }
    var tint: Color {
        switch self {
            case .general, .advanced: .gray
            case .appearance, .rules: .purple
            case .input: .indigo
            case .tasks, .tools: .orange
            case .speech: .pink
            case .status: .green
            case .workspaces, .shortcuts: .blue
        }
    }
}

@MainActor struct WorkspaceSettings: View {
    @ObservedObject var settings: WorkspacePreferences
    @ObservedObject var draft: SettingsDraft
    @ObservedObject private var strings = InterfaceStrings.shared
    @State private var page: SettingsPage? = .general
    @State private var discard = false
    @State private var query = ""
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
                TextField("Search settings", text: $query).textFieldStyle(.roundedBorder)
                if query.isEmpty {
                    pages("Desktop", [.general, .appearance, .workspaces, .rules])
                    pages("Controls", [.input, .shortcuts, .speech])
                    pages("System", [.tools, .tasks, .status, .advanced])
                } else {
                    let hits = SettingsPage.allCases.filter { $0.matches(query) }
                    if hits.isEmpty { Text("No matching settings").foregroundStyle(.secondary) }
                    pages("Results", hits)
                    Button("Clear search") { query = "" }.buttonStyle(.link)
                }
            }.listStyle(.sidebar).navigationSplitViewColumnWidth(min: 190, ideal: 214, max: 260)
        } detail: {
            VStack(spacing: 0) {
                Group {
                    switch current {
                        case .shortcuts: ShortcutSettings(draft: draft)
                        case .advanced: ConfigurationPane(draft: draft)
                        case .status: SystemStatus(draft: draft)
                        default: SettingsPane(page: current, settings: settings, draft: draft)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    Image(systemName: draft.dirty ? "circle.fill" : "checkmark.circle.fill").foregroundStyle(draft.dirty ? Color.orange : .secondary).font(.caption)
                    Text(draft.dirty ? "Unsaved changes · Apply to save" : "Configuration saved").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if !current.options.isEmpty { ResetSettingMenu(page: current, draft: draft) }
                    Button("Revert") { discard = true }.disabled(!draft.dirty)
                    Button("Apply") { draft.save() }.keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent).disabled(!draft.dirty || draft.saving || draft.file == nil)
                }.padding(.horizontal, 16).padding(.vertical, 10)
                    .sagradaGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 16).padding(.bottom, 14).padding(.top, 6)
            }.navigationTitle(current.title)
                .background(alignment: .topTrailing) {
                    RadialGradient(colors: [current.tint.opacity(0.10), .clear], center: .topTrailing, startRadius: 0, endRadius: 360)
                        .ignoresSafeArea().allowsHitTesting(false)
                }
        }
        .frame(minWidth: 460, idealWidth: 940, minHeight: 300, idealHeight: 660)
        .onReceive(settings.$ruleWindow.compactMap { $0 }) { _ in query = ""; page = .rules }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in draft.refreshFromDisk() }
        .confirmationDialog("Discard unsaved changes?", isPresented: $discard) {
            Button("Reload from disk", role: .destructive) { draft.load() }
        }
        .alert("Configuration", isPresented: Binding(get: { draft.problem != nil }, set: { if !$0 { draft.problem = nil } })) {
            Button("OK") { draft.problem = nil }
        } message: { Text(draft.problem ?? "") }
        .environment(\.locale, strings.language.locale)
    }

    private func pages(_ name: String, _ items: [SettingsPage]) -> some View {
        Section(LocalizedStringKey(name)) {
            ForEach(items) { entry in
                Label {
                    Text(entry.title)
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
