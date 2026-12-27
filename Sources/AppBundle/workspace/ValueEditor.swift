import AppKit
import SwiftUI

extension ValueEdit {
    static let conditions = ["if.app-id", "if.workspace", "if.app-name-regex-substring", "if.window-title-regex-substring", "if.during-aerospace-startup"]
    static let labels = ["if.app-id": "Application", "if.workspace": "On workspace", "if.app-name-regex-substring": "App name contains", "if.window-title-regex-substring": "Window title contains", "if.during-aerospace-startup": "When opening", "run": "Actions", "if": "Custom condition", "on-focus-changed": "When focus changes", "on-mode-changed": "When shortcut mode changes", "on-focused-monitor-changed": "When display focus changes", "exec-on-workspace-change": "When switching workspaces"]
    @MainActor var summary: String {
        if section == "gaps" || key == "accordion-padding" { return "Per display" }
        if key == "if.during-aerospace-startup" { return raw == "true" ? "During startup" : "After startup" }
        guard let values = SettingValues.strings(raw) else { return "Custom configuration" }
        if values.isEmpty { return "Not set" }
        if section == "workspace-to-monitor-force-assignment" { return values.map { $0.capitalized }.joined(separator: " → ") }
        if key == "if.app-id", let id = values.first, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return app.deletingPathExtension().lastPathComponent }
        if key == "run" || (section.isEmpty && key != "persistent-workspaces" && key != "exec-on-workspace-change") { return ActionChoice.summary(values) }
        return values.joined(separator: " · ")
    }
}

struct DisplayGap: Identifiable {
    let id = UUID()
    var display: String
    var points: Int
    static func decode(_ raw: String) -> [DisplayGap]? {
        guard let value = SettingValues.decode(raw) else { return nil }
        let values = value as? [Any] ?? [value]
        guard let fallback = values.last as? Int64 else { return nil }
        var result = [DisplayGap]()
        for entry in values.dropLast() {
            guard let rule = entry as? [String: Any], let monitor = rule["monitor"] as? [String: Any],
                  let (key, value) = monitor.first, let points = value as? Int64 else { return nil }
            result.append(.init(display: key, points: Int(points)))
        }
        return result + [DisplayGap(display: "", points: Int(fallback))]
    }
    static func encode(_ gaps: [DisplayGap]) -> String {
        let fallback = String(gaps.last?.points ?? 0)
        if gaps.count < 2 { return fallback }
        let entries = gaps.dropLast().map { "{ monitor.\(SettingsDocument.quoted($0.display)) = \($0.points) }" }
        return "[" + (entries + [fallback]).joined(separator: ", ") + "]"
    }
}

@MainActor struct ValueEditor: View {
    @ObservedObject var draft: SettingsDraft
    let item: ValueEdit
    @State private var key = ""
    @State private var value = ""
    @State private var values: [String] = []
    @State private var gaps: [DisplayGap] = []
    @State private var unsupported = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    private var rule: Bool { item.section.hasPrefix("on-window-detected#") }
    private var assignment: Bool { item.section == "workspace-to-monitor-force-assignment" }
    private var gap: Bool { item.section == "gaps" || key == "accordion-padding" }
    private var available: [String] { ValueEdit.conditions.filter { draft.document.field(item.section, $0) == nil } }
    private var list: Bool { assignment || key == "persistent-workspaces" || key == "exec-on-workspace-change" }
    private var actions: Bool { key == "run" || (item.section.isEmpty && !list && !gap) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(item.label).font(.title2.bold())
            if item.key.isEmpty {
                if rule {
                    Picker("Match", selection: $key) {
                        ForEach(available, id: \.self) { Text(ValueEdit.labels[$0] ?? $0).tag($0) }
                    }.onChange(of: key) { _ in value = "" }
                } else {
                    TextField(assignment ? "Workspace name" : item.section == "exec.env-vars" ? "Variable name" : "New key name", text: $key)
                }
            }
            ScrollView { editor.frame(maxWidth: .infinity, alignment: .leading).padding(3) }.frame(height: actions || list || gap ? 260 : 115)
            if let error { Text(error).font(.callout).foregroundStyle(.red).lineLimit(4) }
            HStack {
                if draft.document.field(item.section, item.key) != nil && item.key != "run" {
                    Button("Remove", role: .destructive) { draft.put(item.section, item.key, nil); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { submit() }.keyboardShortcut(.defaultAction).disabled(unsupported || key.isEmpty)
            }
        }.padding(24).frame(width: 520).textFieldStyle(.roundedBorder).onAppear {
            draft.editingSheet = true
            key = item.key.isEmpty && rule ? available.first ?? "" : item.key
            if gap {
                gaps = DisplayGap.decode(item.raw) ?? []
                unsupported = gaps.isEmpty
            } else if key == "if.during-aerospace-startup" { value = item.raw }
            else {
                let decoded = SettingValues.strings(item.raw)
                unsupported = decoded == nil
                values = decoded ?? []
                value = values.first ?? ""
            }
        }.onDisappear { draft.editingSheet = false; draft.refreshFromDisk() }
    }
    @ViewBuilder private var editor: some View {
        if unsupported {
            Text("This custom expression is preserved. Use Configuration → Open in external editor to change it.")
        } else if gap {
            VStack(alignment: .leading, spacing: 12) {
                ForEach($gaps) { $entry in
                    HStack {
                        if entry.id == gaps.last?.id { Text("Other displays") } else { display($entry.display) }
                        Spacer()
                        Stepper("\(entry.points) pt", value: $entry.points, in: 0...1000)
                        if entry.id != gaps.last?.id { Button("Remove") { gaps.removeAll { $0.id == entry.id } } }
                    }
                }
                Button("Add display override") { gaps.insert(DisplayGap(display: "main", points: gaps.last?.points ?? 0), at: 0) }
            }
        } else if actions {
            ActionListEditor(commands: $values, document: draft.document)
        } else if list {
            VStack(alignment: .leading, spacing: 10) {
                Text(assignment ? "First available display wins. Add fallback displays below." : key == "persistent-workspaces" ? "These workspaces stay visible even when empty." : "Choose an executable, then add one argument per row.").foregroundStyle(.secondary)
                ForEach(values.indices, id: \.self) { i in
                    let field = Binding<String>(get: { values.indices.contains(i) ? values[i] : "" }, set: { if values.indices.contains(i) { values[i] = $0 } })
                    HStack {
                        if assignment { display(field) } else { TextField(key == "persistent-workspaces" ? "Workspace" : i == 0 ? "Executable path" : "Argument", text: field) }
                        if i > 0 { Button { values.swapAt(i, i - 1) } label: { Image(systemName: "arrow.up") } }
                        Button { values.remove(at: i) } label: { Image(systemName: "minus.circle") }
                    }
                }
                Button(assignment ? "Add display" : key == "persistent-workspaces" ? "Add workspace" : "Add item") { values.append(assignment ? "main" : "") }
                if key == "exec-on-workspace-change" {
                    Button("Choose executable…") {
                        let panel = NSOpenPanel()
                        if panel.runModal() == .OK, let url = panel.url { values = [url.path] + values.dropFirst() }
                    }
                }
            }
        } else if item.section == "key-mapping.key-notation-to-key-code" {
            Picker("Physical key", selection: $value) {
                Text("Choose a key").tag("")
                ForEach(keyNotationToKeyCode.keys.sorted(), id: \.self) { Text(ShortcutSettings.pretty($0)).tag($0) }
            }
        } else if key == "if.during-aerospace-startup" {
            Picker("When", selection: Binding(get: { value == "false" ? "false" : "true" }, set: { value = $0 })) { Text("During startup").tag("true"); Text("After startup").tag("false") }
        } else if key == "if.app-id" {
            HStack {
                TextField("Application ID", text: $value)
                Button("Choose app…") { if let url = chooseApplication(), let id = Bundle(url: url)?.bundleIdentifier { value = id } }
            }
        } else {
            TextField(ValueEdit.labels[key] ?? "Value", text: $value)
            if key.contains("regex") { Text("Case-insensitive. Regular expressions are supported.").font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func display(_ binding: Binding<String>) -> some View {
        HStack {
            TextField("Display name or number", text: binding)
            Menu("Choose") {
                Button("Main display") { binding.wrappedValue = "main" }
                Button("Secondary display") { binding.wrappedValue = "secondary" }
                ForEach(NSScreen.screens, id: \.self) { screen in Button(screen.localizedName) { binding.wrappedValue = NSRegularExpression.escapedPattern(for: screen.localizedName) } }
            }.frame(width: 94)
        }
    }
    private func submit() {
        let name = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = "Choose a name."; return }
        let field = item.key.isEmpty && !rule && name.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) == nil ? SettingsDocument.quoted(name) : name
        if item.key.isEmpty, draft.document.field(item.section, field) != nil { error = "This entry already exists."; return }
        let raw: String
        if gap { raw = DisplayGap.encode(gaps) }
        else if list || actions {
            guard !values.contains(""), !(values.isEmpty && (assignment || key == "run")) else { error = "Complete or remove empty rows."; return }
            raw = SettingValues.encode(values, array: list)
        } else if key == "if.during-aerospace-startup" { raw = value == "false" ? "false" : "true" }
        else {
            guard !value.isEmpty || item.section == "exec.env-vars" else { error = "Choose a value."; return }
            raw = SettingsDocument.quoted(value)
        }
        let source = draft.document.edited(item.section, field, raw)
        if let diagnostic = parseConfig(source).errors.first { error = diagnostic.description(.error); return }
        draft.text = source
        dismiss()
    }
}
