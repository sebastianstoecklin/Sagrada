import AppKit
import Common
import HotKey
import SwiftUI

@MainActor final class ShortcutOverview {
    static let shared = ShortcutOverview()
    private var shortcut: HotKey?
    private var windowRule: HotKey?
    private var panel: NSPanel?

    func bind(_ bindings: [String: HotkeyBinding]?) {
        shortcut?.isPaused = true
        shortcut = nil
        windowRule?.isPaused = true
        windowRule = nil
        guard let bindings, !serverArgs.isReadOnly else { return }
        if let (flags, code) = config.shortcuts.resolved(.windowRule, unlessBound: bindings) {
            windowRule = HotKey(key: code, modifiers: flags) { WorkspacePreferences.shared.createWindowRule() }
        }
        guard let (flags, code) = config.shortcuts.resolved(.overview, unlessBound: bindings) else { return }
        shortcut = HotKey(key: code, modifiers: flags) { ShortcutOverview.shared.toggle() }
    }

    func toggle() {
        if let panel, panel.isVisible { panel.orderOut(nil); return }
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        NSPanelHud.configureGlassWindow(panel)
        panel.title = InterfaceStrings.text("Keyboard Shortcuts")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.contentView = NSHostingView(rootView: ShortcutGuide())
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 900, height: 700)
        panel.setContentSize(NSSize(width: min(940, screen.width - 44), height: min(650, screen.height - 44)))
        panel.center()
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }
}

@MainActor struct ShortcutGuide: View {
    struct Entry: Identifiable {
        let mode, title, chord: String
        var id: String { mode + "/" + chord }
    }
    let rows: [Entry]
    @State private var query = ""
    @State private var mode = ""
    @FocusState private var searching: Bool

    init() {
        var entries = [Entry]()
        let bindings = activeMode.flatMap { config.modes[$0]?.bindings } ?? [:]
        for action in UtilityShortcut.allCases {
            guard config.shortcuts.resolved(action, unlessBound: bindings) != nil else { continue }
            if action == .dictation && !config.dictation.enabled { continue }
            if (action == .scratchpad || action == .store) && (!WorkspacePreferences.shared.scratchKeys || activeMode != mainModeId) { continue }
            entries.append(Entry(mode: InterfaceStrings.text("Utilities"), title: InterfaceStrings.text(action.title), chord: config.shortcuts[action]))
        }
        for name in config.modes.keys.sorted() {
            guard let group = config.modes[name] else { continue }
            let items = group.bindings.values.map { binding in
                let actions = binding.commands.shellOfCommandsDescription.components(separatedBy: "; ")
                return Entry(mode: name.capitalized, title: ActionChoice.summary(actions), chord: binding.descriptionWithKeyNotation)
            }
            entries += items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        rows = entries
    }

    private var groups: [String] { rows.reduce(into: []) { if !$0.contains($1.mode) { $0.append($1.mode) } } }
    private var matches: [Entry] {
        rows.filter { row in
            (mode.isEmpty || row.mode == mode) && (query.isEmpty || [row.title, row.chord, ShortcutSettings.pretty(row.chord)].contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HUDIcon(symbol: "keyboard")
                Text("Keyboard Shortcuts").font(.title2.bold())
                Spacer()
                Picker("Mode", selection: $mode) {
                    Text("All modes").tag("")
                    ForEach(groups, id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 142)
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find an action or key combination", text: $query).textFieldStyle(.plain).focused($searching)
                Text("\(matches.count)").monospacedDigit().foregroundStyle(.secondary)
            }.padding(11).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 18)], spacing: 6) {
                    ForEach(groups, id: \.self) { group in
                        let items = matches.filter { $0.mode == group }
                        if !items.isEmpty {
                            Section {
                                ForEach(items) { item in
                                    HStack {
                                        Text(item.title).lineLimit(2).help(item.title)
                                        Spacer()
                                        Text(ShortcutSettings.pretty(item.chord)).font(.system(.body, design: .rounded, weight: .semibold))
                                            .padding(.horizontal, 8).padding(.vertical, 4).background(.background, in: RoundedRectangle(cornerRadius: 6))
                                    }.padding(.horizontal, 10).frame(minHeight: 40).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                                }
                            } header: {
                                Text(group).font(.headline).foregroundStyle(Color.accentColor).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                            }
                        }
                    }
                }
            }.overlay { if matches.isEmpty { Text("No matching shortcuts").foregroundStyle(.secondary) } }
            HStack {
                Text("Settings → Shortcuts to customize").foregroundStyle(.secondary)
                Spacer()
                Button("Close  ·  Esc") { ShortcutOverview.shared.toggle() }.keyboardShortcut(.cancelAction)
            }.font(.callout)
        }.padding(22).frame(minWidth: 450, maxWidth: .infinity, minHeight: 350, maxHeight: .infinity).hudSurface()
            .onAppear { searching = true }
            .onExitCommand { ShortcutOverview.shared.toggle() }
    }
}
