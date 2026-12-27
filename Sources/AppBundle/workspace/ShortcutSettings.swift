import AppKit
import Common
import HotKey
import SwiftUI

private struct ShortcutRow: Identifiable {
    let section: String
    let key: String
    let chord: String
    let command: String
    var id: String { section + "/" + key }
    var title: String {
        if section == "shortcuts" { return command }
        return ActionChoice.summary(SettingValues.strings(command) ?? ["Custom action"])
    }
}

@MainActor struct ShortcutSettings: View {
    @ObservedObject var draft: SettingsDraft
    @State private var query = ""
    @State private var selected = "mode.main.binding"
    @State private var editing: ShortcutRow?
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
                        Text(group == "shortcuts" ? "Utilities" : String(group.dropFirst(5).dropLast(8)).capitalized).tag(group)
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
                        Text(row.title).lineLimit(2).truncationMode(.middle).help(row.title)
                        Spacer()
                        Text(Self.pretty(row.chord)).font(.system(.body, design: .rounded, weight: .medium))
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }.listStyle(.inset).overlay { if filtered.isEmpty { Text("No matching shortcuts").foregroundStyle(.secondary) } }
            Text("Select a shortcut to record a new key combination or edit its command. Mode bindings take priority over utilities.")
                .font(.caption).foregroundStyle(.secondary).padding(14)
        }.onAppear { if !groups.contains(selected) { selected = "shortcuts" } }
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
            Text(utility ? row.command : "Keyboard Shortcut").font(.title2.bold())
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
