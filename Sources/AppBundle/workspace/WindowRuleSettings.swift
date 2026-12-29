import AppKit
import Common
import SwiftUI

extension SettingsDocument {
    var placementSections: [String] { order.filter { $0.hasPrefix("window-rules#") } }

    // A standalone layout callback has a direct representation in the editor.
    // Never flatten a callback chain: order and continuation have their own semantics.
    var simpleLayoutCallback: String? {
        let callbacks = order.filter { $0.hasPrefix("on-window-detected#") }
        guard callbacks.count == 1, let section = callbacks.first,
              fields.filter({ $0.section == section }).allSatisfy({ ["if.app-id", "run", "check-further-callbacks"].contains($0.key) }),
              value(section, "check-further-callbacks", "false") == "false",
              ["layout floating", "layout tiling"].contains(value(section, "run")) else { return nil }
        let id = value(section, "if.app-id")
        guard !id.isEmpty, !placementSections.contains(where: { [id, "*"].contains(value($0, "app-id")) }) else { return nil }
        return section
    }

    func placementApp(_ key: String) -> String { value(key, key.hasPrefix("on-window-detected#") ? "if.app-id" : "app-id") }
    func placementBehavior(_ key: String) -> String {
        key.hasPrefix("on-window-detected#") ? String(value(key, "run").dropFirst(7)) : value(key, "behavior")
    }

    /// Keep unrelated TOML, including legacy callbacks, intact. Insert a new exception
    /// before a broader rule that would otherwise swallow it.
    func savingPlacement(_ section: String?, appID: String, kind: WindowRule.Kind, behavior: WindowRule.Behavior,
                         pattern: String = "", commands: [String] = []) -> String {
        if let legacy = simpleLayoutCallback, section == legacy || appID == placementApp(legacy) || appID == "*" {
            let base = SettingsDocument(removingTable(legacy))
            if section == legacy {
                return base.savingPlacement(nil, appID: appID, kind: kind, behavior: behavior, pattern: pattern, commands: commands)
            }
            let old = base.savingPlacement(nil, appID: placementApp(legacy), kind: .all,
                                           behavior: WindowRule.Behavior(rawValue: placementBehavior(legacy)) ?? .automatic)
            return SettingsDocument(old).savingPlacement(section, appID: appID, kind: kind, behavior: behavior, pattern: pattern, commands: commands)
        }
        let fields: [(String, String?)] = [
            ("app-id", Self.quoted(appID)), ("kind", Self.quoted(kind.rawValue)), ("behavior", Self.quoted(behavior.rawValue)),
            ("title-regex", pattern.isEmpty ? nil : Self.quoted(pattern)), ("run", commands.isEmpty ? nil : SettingValues.encode(commands)),
        ]
        if let section {
            return fields.reduce(source) { SettingsDocument($0).edited(section, $1.0, $1.1) }
        }
        let fallback = placementSections.first { key in
            let app = value(key, "app-id")
            let type = value(key, "kind", "all")
            let title = value(key, "title-regex")
            return (app == appID || app == "*") && (type == kind.rawValue || type == "all") && (title.isEmpty || title == pattern)
        }
        let assignments = fields.compactMap { key, raw in raw.map { key + " = " + $0 } }
        var result = lines
        result.insert(contentsOf: ["", "[[window-rules]]"] + assignments + [""], at: fallback.flatMap { sections[$0] } ?? lines.count)
        return result.joined(separator: newline)
    }

    func movingPlacement(_ source: String, to target: String) -> String {
        var keys = placementSections
        guard let from = keys.firstIndex(of: source), let to = keys.firstIndex(of: target), from != to else { return self.source }
        keys.insert(keys.remove(at: from), at: to)
        func block(_ key: String) -> Range<Int> {
            let start = sections[key] ?? lines.count
            let end = fields.last(where: { $0.section == key })?.rows.upperBound ?? start + 1
            return start..<end
        }
        var result = lines
        for (old, new) in zip(placementSections, keys).reversed() where old != new {
            result.replaceSubrange(block(old), with: lines[block(new)])
        }
        return result.joined(separator: newline)
    }
}

@MainActor private struct RuleApp: View {
    let id: String
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22)
            Text(verbatim: url.deletingPathExtension().lastPathComponent)
        } else if id == "*" { Text("All applications") }
        else { Text(verbatim: id) }
    }
}

@MainActor struct WindowRuleSettings: View {
    @ObservedObject var draft: SettingsDraft
    @State private var edit: Edit?
    private struct Edit: Identifiable { let id: String?; var window: UInt32? }
    private var doc: SettingsDocument { draft.document }

    var body: some View {
        Section {
            Text("Sagrada arranges new windows automatically. The first matching rule wins.").foregroundStyle(.secondary)
            ForEach(doc.placementSections + [doc.simpleLayoutCallback].compactMap { $0 }, id: \.self) { key in
                HStack {
                    RuleApp(id: doc.placementApp(key))
                    VStack(alignment: .leading) {
                        Text(LocalizedStringKey(WindowRule.Kind(rawValue: doc.value(key, "kind", "all"))?.title ?? "All windows"))
                        if let title = doc.field(key, "title-regex") { Text(verbatim: title.value).font(.caption).lineLimit(1) }
                    }.foregroundStyle(.secondary)
                    Spacer()
                    Text(LocalizedStringKey(doc.placementBehavior(key).capitalized))
                    if key != doc.simpleLayoutCallback, let commands = SettingValues.strings(doc.field(key, "run")?.value ?? ""), !commands.isEmpty {
                        Image(systemName: "bolt.fill").help(ActionChoice.summary(commands))
                    }
                    Button { edit = Edit(id: key) } label: { Image(systemName: "pencil") }.help("Edit rule")
                    Button(role: .destructive) { draft.text = doc.removingTable(key) } label: { Image(systemName: "trash") }.help("Remove rule")
                }.draggable(key).dropDestination(for: String.self) { items, _ in
                    guard let source = items.first, doc.placementSections.contains(source), doc.placementSections.contains(key) else { return false }
                    let moved = doc.movingPlacement(source, to: key)
                    if let issue = parseConfig(moved).errors.first { draft.problem = issue.description(.error); return false }
                    draft.text = moved
                    return true
                }
            }
            Button { edit = Edit(id: nil) } label: { Label("Add rule", systemImage: "plus") }
        }.onReceive(WorkspacePreferences.shared.$ruleWindow.compactMap { $0 }) { id in
            edit = Edit(id: nil, window: id)
        }.sheet(item: $edit) { item in
            WindowRuleEditor(draft: draft, section: item.id, initialWindow: item.window)
        }
    }
}

@MainActor private struct WindowRuleEditor: View {
    @ObservedObject var draft: SettingsDraft
    let section: String?
    let initialWindow: UInt32?
    @Environment(\.dismiss) private var dismiss
    @State private var fromWindow = false
    @State private var appID = ""
    @State private var kind = WindowRule.Kind.all
    @State private var behavior = WindowRule.Behavior.automatic
    @State private var pattern = ""
    @State private var titleMode = "Any title"
    private var titlePattern: String {
        let literal = NSRegularExpression.escapedPattern(for: pattern)
        switch titleMode {
            case "Is": return "^" + literal + "$"
            case "Contains": return literal
            case "Starts with": return "^" + literal
            case "Regular expression": return pattern
            default: return ""
        }
    }
    @State private var commands: [String] = []
    @State private var destination = ""
    @State private var error: String?
    @State private var search = ""
    @State private var choices: [Choice] = []
    @State private var selected: UInt32?
    @State private var report: Report?
    @State private var revision = 0
    private struct Choice: Identifiable {
        let id: UInt32
        let appID: String
        let label: String
    }
    private struct Report {
        let facts: WindowAssessment
        let decision: WindowDecision
        let actual: WindowRule.Behavior
        let callback: Int?
    }
    private var filteredChoices: [Choice] {
        choices.filter { search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) }
    }
    private var doc: SettingsDocument { draft.document }
    private var ready: Bool {
        !appID.isEmpty && (titleMode == "Any title" || !pattern.isEmpty) &&
            (!fromWindow || (report?.decision.reason.protected == false && filteredChoices.contains { $0.id == selected }))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(section == nil ? "Add rule" : "Edit rule").font(.title2.bold())
            Picker("Application", selection: $fromWindow) {
                Text("Application").tag(false)
                Text("Open window").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Form {
                Section {
                    if fromWindow { windows } else {
                        HStack {
                            RuleApp(id: appID)
                            Spacer()
                            Button("Choose application…") {
                                if let url = chooseApplication(), let id = Bundle(url: url)?.bundleIdentifier { appID = id }
                            }
                            Button("All applications") { appID = "*" }
                        }
                    }
                    Picker("Window type", selection: $kind) {
                        ForEach(WindowRule.Kind.allCases, id: \.self) { Text(LocalizedStringKey($0.title)).tag($0) }
                    }
                    titleCondition
                }
                Section {
                    Picker("Behavior", selection: $behavior) {
                        ForEach(WindowRule.Behavior.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue.capitalized)).tag($0) }
                    }.pickerStyle(.segmented)
                    explanation.font(.caption).foregroundStyle(.secondary)
                    if behavior != .ignore {
                        destinationPicker
                        DisclosureGroup("Additional actions") { ActionListEditor(commands: $commands, document: doc) }
                    }
                }
                DisclosureGroup("Technical details") {
                    if fromWindow, let report {
                        LabeledContent("Bundle ID", value: appID)
                        LabeledContent("AX role", value: [report.facts.role, report.facts.subrole].compactMap { $0 }.joined(separator: " / "))
                        LabeledContent("Resizable", value: answer(report.facts.resizable))
                        LabeledContent("Fullscreen button enabled", value: answer(report.facts.fullscreen))
                        LabeledContent("Modal", value: answer(report.facts.modal))
                    } else { TextField("Bundle ID", text: $appID) }
                }
            }.formStyle(.grouped)
            if let error { Text(verbatim: error).foregroundStyle(.red).lineLimit(3) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { submit() }.keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }.padding(20).frame(width: 580, height: 630)
        .onAppear {
            draft.editingSheet = true
            if let initialWindow {
                selected = initialWindow
                fromWindow = true
                WorkspacePreferences.shared.ruleWindow = nil
            }
            guard let section else { return }
            appID = doc.placementApp(section)
            kind = WindowRule.Kind(rawValue: doc.value(section, "kind", "all")) ?? .all
            behavior = WindowRule.Behavior(rawValue: doc.placementBehavior(section)) ?? .automatic
            if section == doc.simpleLayoutCallback { return }
            pattern = doc.value(section, "title-regex")
            if !pattern.isEmpty {
                // Recover a simple title filter only if it round-trips exactly.
                let original = pattern
                let anchored = pattern.hasPrefix("^")
                let exact = anchored && pattern.hasSuffix("$")
                titleMode = exact ? "Is" : anchored ? "Starts with" : "Contains"
                let body = String(pattern.dropFirst(anchored ? 1 : 0).dropLast(exact ? 1 : 0))
                pattern = body.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
                if pattern.isEmpty || titlePattern != original { titleMode = "Regular expression"; pattern = original }
            }
            commands = SettingValues.strings(doc.field(section, "run")?.value ?? "") ?? []
            if let first = commands.first, destinations.contains(where: { $0.command == first }) { destination = commands.removeFirst() }
        }.onDisappear { draft.editingSheet = false; draft.refreshFromDisk() }
    }

    private func answer(_ value: Bool?) -> String { InterfaceStrings.text(value.map { $0 ? "Yes" : "No" } ?? "Unknown") }
    private var explanation: Text {
        switch behavior {
            case .automatic: Text("Sagrada chooses the layout for this window.")
            case .tiling: Text("Arrange the window alongside other tiles.")
            case .floating: Text("Keep the window on its workspace, but let me position it freely.")
            case .ignore: Text("Leave the window to macOS. No workspace or actions apply.")
        }
    }
    private var titleCondition: some View {
        HStack {
            Picker("Window title", selection: $titleMode) {
                ForEach(["Any title", "Is", "Contains", "Starts with", "Regular expression"], id: \.self) {
                    Text(LocalizedStringKey($0)).tag($0)
                }
            }
            if titleMode != "Any title" { TextField("Window title", text: $pattern).labelsHidden().textFieldStyle(.roundedBorder) }
            if fromWindow, let title = report?.facts.title, !title.isEmpty {
                Button("Use title") { titleMode = "Is"; pattern = title }
            }
        }
    }
    private struct Destination { let label: String; let command: String }
    private var destinations: [Destination] {
        let names = SettingValues.strings(doc.field("", "persistent-workspaces")?.value ?? "") ?? []
        let available = Set(names + TrayMenuModel.shared.workspaces.map(\.name) + (1...9).map(String.init))
        let spaces = available.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map {
            Destination(label: $0, command: ["move-node-to-workspace", $0].joinArgs())
        }
        return spaces + sortedMonitorInfos.enumerated().map { Destination(label: $0.element.name, command: "move-node-to-monitor \($0.offset + 1)") }
    }
    private var destinationPicker: some View {
        Picker("Workspace or display", selection: $destination) {
            Text("No change").tag("")
            ForEach(destinations, id: \.command) { Text(verbatim: $0.label).tag($0.command) }
        }
    }

    @ViewBuilder private var windows: some View {
        HStack {
            TextField("Search windows", text: $search)
            Button { revision += 1 } label: { Image(systemName: "arrow.clockwise") }.help("Refresh")
        }.task(id: revision) { await refresh() }
        ScrollView {
            LazyVStack(alignment: .leading) {
                if filteredChoices.isEmpty { Text("No windows available").foregroundStyle(.secondary) }
                ForEach(filteredChoices) { choice in
                    Button {
                        if selected != choice.id { report = nil; selected = choice.id }
                    } label: {
                        HStack {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: choice.appID) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            }
                            Text(verbatim: choice.label).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if selected == choice.id { Image(systemName: "checkmark") }
                        }.padding(3).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.frame(height: 110).task(id: selected) { await inspect() }
        if let report, let choice = filteredChoices.first(where: { $0.id == selected }) {
            LabeledContent("Window", value: choice.label).lineLimit(1).truncationMode(.middle)
            LabeledContent("Current behavior", value: InterfaceStrings.text(report.actual.rawValue.capitalized))
            if let callback = report.callback {
                LabeledContent("Placement changed by", value: InterfaceStrings.text("Legacy actions") + " #\(callback)")
            } else {
                LabeledContent("Reason", value: InterfaceStrings.text(report.decision.reason.rawValue) + (report.decision.ruleNumber.map { " #\($0)" } ?? ""))
            }
            if report.decision.reason.protected { Text("This window cannot be changed by a rule.").foregroundStyle(.secondary) }
        }
    }
    private func refresh() async {
        guard !isUnitTest else { return }
        var result: [Choice] = []
        let preferred = [selected, focus.windowOrNil?.windowId, prevFocus?.windowOrNil?.windowId].compactMap { $0 }
        for window in MacWindow.allWindows where window.layoutReason == .standard && window.isBound {
            guard let id = window.app.rawAppBundleId else { continue }
            let title = (try? await window.getTitle(.cancellable)) ?? ""
            guard !Task.isCancelled else { return }
            let label = [window.app.name ?? id, title.isEmpty ? "#\(window.windowId)" : title, window.nodeWorkspace?.name].compactMap { $0 }.joined(separator: " · ")
            result.append(Choice(id: window.windowId, appID: id, label: label))
        }
        choices = result.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        let next = preferred.first { id in choices.contains { $0.id == id } } ?? choices.first?.id
        if selected == next { await inspect() } else { selected = next }
    }
    private func inspect() async {
        report = nil
        guard let id = selected, let window = MacWindow.allWindowsMap[id], let bundle = window.app.rawAppBundleId,
              let decision = try? await window.reassess(.cancellable), let facts = window.assessment,
              !Task.isCancelled, selected == id, MacWindow.allWindowsMap[id] === window else { return }
        appID = bundle
        kind = facts.kind
        let actual: WindowRule.Behavior = window.parent === macosPopupWindowsContainer ? .ignore : window.isFloating ? .floating : .tiling
        report = Report(facts: facts, decision: decision, actual: actual, callback: window.placementCallback)
    }
    private func submit() {
        let actions = (destination.isEmpty ? [] : [destination]) + commands
        let text = doc.savingPlacement(section, appID: appID, kind: kind, behavior: behavior, pattern: titlePattern,
                                       commands: behavior == .ignore ? [] : actions)
        let result = parseConfig(text)
        guard result.errors.isEmpty else { error = result.errors.map { $0.description(.error) }.joined(separator: "\n"); return }
        draft.text = text
        dismiss()
    }
}
