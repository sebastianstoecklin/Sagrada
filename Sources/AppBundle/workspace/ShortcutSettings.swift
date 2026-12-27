import AppKit
import Common
import HotKey
import SwiftUI

struct SystemShortcut: Hashable {
    let key: Int
    let modifiers: UInt
    init(_ key: Int, _ flags: NSEvent.ModifierFlags) {
        self.key = key
        modifiers = flags.intersection([.command, .control, .option, .shift, .function]).rawValue
    }

    static func enabled(in entries: [String: Any]) -> Set<SystemShortcut> {
        var result = Set<SystemShortcut>()
        for entry in entries.values {
            guard let shortcut = entry as? [String: Any], shortcut["enabled"] as? Bool == true,
                  let value = shortcut["value"] as? [String: Any], let parts = value["parameters"] as? [Int],
                  parts.count == 3, (0..<128).contains(parts[1]), parts[2] >= 0 else { continue }
            result.insert(SystemShortcut(parts[1], .init(rawValue: UInt(parts[2]))))
        }
        // macOS may omit untouched screenshot defaults from its preference domain.
        for capture in Screenshots.Capture.allCases {
            if let shortcut = capture.shortcut(in: entries) {
                result.insert(SystemShortcut(Int(shortcut.keyCode), .init(rawValue: UInt(shortcut.flags.rawValue))))
            }
        }
        return result
    }
}

private struct ShortcutRow: Identifiable {
    let section: String
    let key: String
    let chord: String
    let command: String
    var id: String { section + "/" + key }
    @MainActor var title: String {
        if section == "shortcuts" { return InterfaceStrings.text(command) }
        return ActionChoice.summary(SettingValues.strings(command) ?? ["Custom action"])
    }
}

@MainActor struct ShortcutSettings: View {
    @ObservedObject var draft: SettingsDraft
    @State private var query = ""
    @State private var selected = "mode.main.binding"
    @State private var editing: ShortcutRow?
    @State private var reserved = Set<SystemShortcut>()
    @State private var mapping = keyNotationToKeyCode
    private func conflicts(_ row: ShortcutRow) -> Bool {
        let keys = row.section == "shortcuts" ? keyNotationToKeyCode : mapping
        guard let (flags, code) = try? parseBinding(row.chord, .emptyRoot, keys).get() else { return false }
        return reserved.contains(SystemShortcut(Int(code.carbonKeyCode), flags))
    }
    private var groups: [String] {
        ["shortcuts"] + draft.document.order.filter { $0.hasPrefix("mode.") && $0.hasSuffix(".binding") }
    }
    private var rows: [ShortcutRow] {
        if selected == "shortcuts" {
            return UtilityShortcut.allCases.map { action in
                ShortcutRow(section: selected, key: action.rawValue, chord: draft.document.value(selected, action.rawValue, action.standard), command: action.title)
            }
        }
        return draft.document.fields.filter { $0.section == selected }.map {
            ShortcutRow(section: selected, key: $0.key, chord: $0.key.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")), command: $0.value)
        }
    }
    private var filtered: [ShortcutRow] {
        rows.filter { query.isEmpty || $0.chord.localizedCaseInsensitiveContains(query) || $0.title.localizedCaseInsensitiveContains(query) || $0.command.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Mode", selection: $selected) {
                    ForEach(groups, id: \.self) { group in
                        Text(group == "shortcuts" ? InterfaceStrings.text("Utilities") : String(group.dropFirst(5).dropLast(8)).capitalized).tag(group)
                    }
                }.labelsHidden().frame(width: 126)
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search actions or keys", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain) }
                }.padding(9).background(.quaternary.opacity(0.55), in: Capsule())
                Button { ShortcutOverview.shared.toggle() } label: { Label("Overview", systemImage: "keyboard") }
                if selected != "shortcuts" {
                    Button { editing = ShortcutRow(section: selected, key: "", chord: "", command: "") } label: { Image(systemName: "plus") }.help("Add shortcut")
                }
            }.padding(.horizontal, 22).padding(.vertical, 16)
            List(filtered) { row in
                Button { editing = row } label: {
                    HStack(spacing: 12) {
                        if conflicts(row) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("This combination is also enabled in macOS Keyboard Shortcuts.")
                        }
                        Text(row.title).lineLimit(2).truncationMode(.middle).help(row.title)
                        Spacer()
                        Text(Self.pretty(row.chord)).font(.system(.body, design: .rounded, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.listStyle(.inset).overlay { if filtered.isEmpty { Text("No matching shortcuts").foregroundStyle(.secondary) } }
            Text("Select a row to record keys or change actions. Orange warnings indicate a possible conflict with macOS. Other apps may also reserve shortcuts.")
                .font(.caption).foregroundStyle(.secondary).padding(14)
        }.onAppear {
            if !groups.contains(selected) { selected = "shortcuts" }
            reserved = SystemShortcut.enabled(in: ScreenshotShortcutSettings.read())
            mapping = parseConfig(draft.text).config.keyMapping.resolve()
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reserved = SystemShortcut.enabled(in: ScreenshotShortcutSettings.read())
        }
            .sheet(item: $editing) { row in ShortcutSheet(draft: draft, row: row) }
    }
    static func pretty(_ raw: String) -> String {
        let glyphs = ["cmd": "⌘", "ctrl": "⌃", "alt": "⌥", "shift": "⇧", "up": "↑", "down": "↓", "left": "←", "right": "→", "enter": "↩", "backtick": "`", "space": "Space", "none": "Off", "slash": "/", "minus": "−", "equal": "=", "comma": ",", "semicolon": ";", "backspace": "⌫", "rightSquareBracket": "]", "leftSquareBracket": "["]
        return raw.split(separator: "-").map { glyphs[String($0)] ?? ($0.count == 1 ? $0.uppercased() : $0.capitalized) }.joined()
    }
}

@MainActor private struct ShortcutSheet: View {
    @ObservedObject var draft: SettingsDraft
    let row: ShortcutRow
    @Environment(\.dismiss) private var dismiss
    @State private var chord = ""
    @State private var commands: [String] = []
    @State private var recording = false
    @State private var error: String?
    @State private var listener: Any?
    private var utility: Bool { row.section == "shortcuts" }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(LocalizedStringKey(utility ? row.command : "Keyboard Shortcut")).font(.title2.bold())
            HStack {
                Text(chord.isEmpty ? "No combination yet" : ShortcutSettings.pretty(chord)).font(.title3.monospaced()).padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                Button(recording ? "Stop recording" : "Record…") { recording ? stop() : start() }
            }
            if recording { Text("Press a key combination. Escape cancels.").foregroundStyle(.secondary) }
            if !utility {
                Text("Actions run from top to bottom.").font(.callout).foregroundStyle(.secondary)
                ScrollView { ActionListEditor(commands: $commands, document: draft.document) }.frame(height: 220)
            } else {
                Button("Disable shortcut") { chord = "none" }.disabled(recording)
            }
            if let error { Text(error).foregroundStyle(.red).lineLimit(5) }
            HStack {
                if !row.key.isEmpty {
                    Button(utility ? "Use default" : "Remove", role: .destructive) { draft.put(row.section, row.key, nil); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { submit() }.keyboardShortcut(.defaultAction).disabled(recording)
            }
        }.padding(24).frame(width: 470)
            .onAppear { draft.editingSheet = true; chord = row.chord; commands = SettingValues.strings(row.command) ?? [] }
            .onDisappear { stop(); draft.editingSheet = false; draft.refreshFromDisk() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }

    private func start() {
        guard listener == nil else { return }
        let mapping = utility ? keyNotationToKeyCode : parseConfig(draft.text).config.keyMapping.resolve()
        pauseShortcutsForRecording()
        recording = true
        listener = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !event.isARepeat else { return nil }
            let code = event.keyCode, flags = event.modifierFlags.toString()
            MainActor.assumeIsolated {
                if code != 53, let key = Key(carbonKeyCode: UInt32(code)),
                   let name = mapping.keys.sorted().first(where: { mapping[$0] == key }) {
                    chord = flags.isEmpty ? name : flags + "-" + name
                }
                stop()
            }
            return nil
        }
        if listener == nil { stop() }
    }
    private func stop() {
        guard recording else { return }
        if let listener { NSEvent.removeMonitor(listener) }
        listener = nil
        recording = false
        Task { await activateMode_nonCancellable(activeMode) }
    }
    private func submit() {
        let key = chord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, utility || (!commands.isEmpty && !commands.contains("")) else { error = "Record a shortcut and choose an action."; return }
        var candidate = draft.document
        if utility {
            candidate = SettingsDocument(candidate.edited(row.section, row.key, SettingsDocument.quoted(key)))
        } else {
            if key != row.key && candidate.field(row.section, key) != nil { error = "That shortcut is already assigned."; return }
            guard (try? parseBinding(key, .emptyRoot, parseConfig(draft.text).config.keyMapping.resolve()).get()) != nil else { error = "Unknown key combination."; return }
            let value = commands == SettingValues.strings(row.command) ? row.command : SettingValues.encode(commands)
            candidate = SettingsDocument(candidate.edited(row.section, row.key.isEmpty ? key : row.key, value, rename: key))
        }
        let result = parseConfig(candidate.source)
        if let diagnostic = result.errors.first { error = diagnostic.description(.error); return }
        if utility, key != "none", let action = UtilityShortcut(rawValue: row.key),
           result.config.shortcuts.resolved(action, unlessBound: result.config.modes[mainModeId]?.bindings ?? [:]) == nil {
            error = "This combination is already assigned in Main."; return
        }
        draft.text = candidate.source
        dismiss()
    }
}
