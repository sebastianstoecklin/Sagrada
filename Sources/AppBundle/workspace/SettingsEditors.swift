import SwiftUI
import Common

struct ValueEdit: Identifiable {
    let id = UUID()
    let label: String
    let section: String
    let key: String
    let raw: String
}


@MainActor struct TaskTriggerEditor: View {
    @ObservedObject var draft: SettingsDraft
    let section: String
    private var mode: String {
        if draft.document.field(section, "interval-minutes") != nil { return "interval" }
        if draft.document.field(section, "on-volume-mounted") != nil { return "mount" }
        let s = draft.document.value(section, "schedule", "manual")
        return s.hasPrefix("daily ") ? "daily" : s
    }
    private func change(_ next: String) {
        var doc = draft.document
        for key in ["interval-minutes", "on-volume-mounted", "schedule"] where doc.field(section, key) != nil {
            doc = SettingsDocument(doc.edited(section, key, nil))
        }
        switch next {
            case "interval": draft.text = doc.edited(section, "interval-minutes", "60")
            case "mount": draft.text = doc.edited(section, "on-volume-mounted", "''")
            default: draft.text = doc.edited(section, "schedule", SettingsDocument.quoted(next == "daily" ? "daily 20:00" : next))
        }
    }
    var body: some View {
        Picker("Trigger", selection: Binding(get: { mode }, set: change)) {
            ForEach(["manual", "startup", "wake", "daily", "interval", "mount"], id: \.self) { Text($0.capitalized).tag($0) }
        }
        if mode == "interval" {
            TextField("Minutes", value: Binding(get: { Int(draft.document.value(section, "interval-minutes")) ?? 60 }, set: { draft.put(section, "interval-minutes", String($0)) }), format: .number.grouping(.never))
        } else if mode == "mount" {
            TextField("Volume name", text: Binding(get: { draft.document.value(section, "on-volume-mounted") }, set: { draft.put(section, "on-volume-mounted", SettingsDocument.quoted($0)) }))
        } else if mode == "daily" {
            TextField("Local time (HH:mm)", text: Binding(get: { String(draft.document.value(section, "schedule").dropFirst(6)) }, set: { draft.put(section, "schedule", SettingsDocument.quoted("daily " + $0)) }))
        }
    }
}

@MainActor struct ConfigurationPane: View {
    @ObservedObject var draft: SettingsDraft
    var body: some View {
        Form {
            Section("Configuration file") {
                if let file = draft.file {
                    Text(verbatim: file.path).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Button { draft.openExternally() } label: {
                    Label("Open in external editor…", systemImage: "arrow.up.forward.app")
                }.disabled(!draft.canOpenExternally)
                if draft.dirty {
                    Text("Apply or revert your changes before opening the file externally.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Configuration") {
                Button("Validate") {
                    let result = parseConfig(draft.text)
                    let messages = result.errors.map { $0.description(.error) } + result.warnings.map { $0.description(.warning) }
                    draft.problem = messages.isEmpty ? "Valid configuration." : messages.joined(separator: "\n")
                }
                Button("Reload") {
                    draft.load()
                    Task { _ = await reloadConfig_nonCancellable() }
                }.disabled(draft.dirty || draft.saving)
                Text("Use the sidebar to change settings. Apply checks your changes and backs up the previous file before saving.").font(.caption).foregroundStyle(.secondary)
            }
            if let skill = AgentSkill.bundled { AgentSkillSection(skill: skill) }
            Section("Your configuration") {
                ForEach([("Keyboard Shortcuts", "mode."), ("Window Rules", "on-window-detected#"), ("Scheduled tasks", "tasks#")], id: \.0) { label, prefix in
                    let count = switch prefix {
                        case "mode.": draft.document.fields.filter { $0.section.hasPrefix(prefix) && $0.section.hasSuffix(".binding") }.count
                        case "on-window-detected#": draft.document.order.filter { $0.hasPrefix(prefix) }.count + draft.document.placementSections.count
                        default: draft.document.order.filter { $0.hasPrefix(prefix) }.count
                    }
                    LabeledContent(LocalizedStringKey(label), value: String(count))
                }
            }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }
}
