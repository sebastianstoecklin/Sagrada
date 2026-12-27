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

@MainActor struct ConfigurationEditor: View {
    @ObservedObject var draft: SettingsDraft
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(draft.file?.path ?? "No configuration selected").font(.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Spacer()
                Button("Validate") {
                    let result = parseConfig(draft.text)
                    let messages = result.errors.map { $0.description(.error) } + result.warnings.map { $0.description(.warning) }
                    draft.problem = messages.isEmpty ? "Valid configuration." : messages.joined(separator: "\n")
                }
                Button("Reload") {
                    draft.load()
                    Task { _ = await reloadConfig_nonCancellable() }
                }.disabled(draft.dirty)
                Button("Open…") { draft.file?.open(with: getTextEditorToOpenConfig()) }.disabled(draft.file == nil)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Your configuration", systemImage: "doc.badge.gearshape").font(.headline)
                    Text("Use the sidebar to change settings. Apply checks your changes and backs up the previous file before saving.")
                    Divider()
                    ForEach([("Keyboard shortcuts", "mode."), ("Window rules", "on-window-detected#"), ("Scheduled tasks", "tasks#")], id: \.0) { label, prefix in
                        LabeledContent(label, value: String(prefix == "mode." ? draft.document.fields.filter { $0.section.hasPrefix(prefix) && $0.section.hasSuffix(".binding") }.count : draft.document.order.filter { $0.hasPrefix(prefix) }.count))
                    }
                }.padding(14)
            }
            DisclosureGroup("Advanced · Edit source directly") {
                TextEditor(text: $draft.text).font(.system(.body, design: .monospaced)).padding(8).frame(minHeight: 180)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            }
            Spacer()
        }.padding(20)
    }
}
