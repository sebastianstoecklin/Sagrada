import AppKit
import Common
import SwiftUI

extension SettingsDocument {
    var placementSections: [String] { order.filter { $0.hasPrefix("window-rules#") } }

    /// Update an exact match in place. Insert narrow rules before an app-wide
    /// fallback without reserializing the rest of the user's TOML document.
    func addingPlacement(_ rule: WindowRule) -> String {
        let sameApp = placementSections.filter { value($0, "app-id") == rule.appID }
        if let match = sameApp.first(where: { value($0, "kind", "all") == rule.kind.rawValue }) {
            return edited(match, "behavior", Self.quoted(rule.behavior.rawValue))
        }
        let fallback = sameApp.first { value($0, "kind", "all") == "all" }
        var result = lines
        let block = ["", "[[window-rules]]", "app-id = \(Self.quoted(rule.appID))",
                     "kind = \(Self.quoted(rule.kind.rawValue))", "behavior = \(Self.quoted(rule.behavior.rawValue))", ""]
        result.insert(contentsOf: block, at: fallback.flatMap { sections[$0] } ?? result.count)
        return result.joined(separator: newline)
    }
}

@MainActor struct WindowRuleSettings: View {
    @ObservedObject var draft: SettingsDraft

    private func binding(_ section: String, _ key: String, _ fallback: String = "") -> Binding<String> {
        Binding(get: { draft.document.value(section, key, fallback) }, set: { draft.put(section, key, SettingsDocument.quoted($0)) })
    }

    var body: some View {
        Section("Window placement") {
            Toggle("Automatic window detection", isOn: Binding(get: {
                draft.document.value("", "automatic-window-detection", "true") == "true"
            }, set: { draft.put("", "automatic-window-detection", String($0)) }))
            Text("System windows and modal dialogs are protected. The first matching personal rule takes priority over automatic placement. Rules apply to newly detected windows.")
                .font(.caption).foregroundStyle(.secondary)
            DisclosureGroup("Built-in rules") {
                ForEach(WindowReason.allCases, id: \.self) { reason in
                    if let behavior = reason.listedBehavior {
                        HStack {
                            if reason.protected { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                            Text(LocalizedStringKey(reason.rawValue))
                            Spacer()
                            Text(LocalizedStringKey(behavior.rawValue.capitalized)).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("When resize support is unknown, the fullscreen button is a fallback. Some apps support tiling without it.")
                    .font(.caption).foregroundStyle(.secondary)
                Text(verbatim: KnownBundleId.buttonlessApps.map(\.rawValue).sorted().joined(separator: ", "))
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        WindowInspector(draft: draft)
        Section("Personal placement rules") {
            ForEach(draft.document.placementSections, id: \.self) { section in
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Bundle ID", text: binding(section, "app-id"), prompt: Text("com.apple.finder"))
                    Picker("Window type", selection: binding(section, "kind", "all")) {
                        ForEach(WindowRule.Kind.allCases, id: \.self) { kind in
                            Text(LocalizedStringKey(kind.title)).tag(kind.rawValue)
                        }
                    }
                    HStack {
                        Picker("Behavior", selection: binding(section, "behavior")) {
                            ForEach(WindowRule.Behavior.allCases, id: \.self) { behavior in
                                Text(LocalizedStringKey(behavior.rawValue.capitalized)).tag(behavior.rawValue)
                            }
                        }.pickerStyle(.segmented)
                        Button(role: .destructive) { draft.text = draft.document.removingTable(section) } label: {
                            Image(systemName: "trash")
                        }.help("Remove rule")
                    }
                }.padding(.vertical, 4)
            }
            Button("Add placement rule") {
                draft.text = draft.document.addingPlacement(.init(appID: "", kind: .all, behavior: .floating))
            }
        }
    }
}

@MainActor private struct WindowInspector: View {
    @ObservedObject var draft: SettingsDraft
    @State private var choices: [Choice] = []
    @State private var selected: UInt32?
    @State private var report: Report?
    @State private var revision = 0

    private struct Choice: Identifiable {
        let id: UInt32
        let label: String
    }

    private struct Report {
        let id: UInt32
        let appID: String?
        let facts: WindowAssessment
        let decision: WindowDecision
        let actual: WindowRule.Behavior
        let callback: Int?
        let canChange: Bool
    }

    var body: some View {
        Section("Window inspector") {
            HStack {
                Picker("Window", selection: $selected) {
                    if choices.isEmpty { Text("No windows available").tag(nil as UInt32?) }
                    ForEach(choices) { choice in Text(verbatim: choice.label).tag(Optional(choice.id)) }
                }
                Button { refresh() } label: { Image(systemName: "arrow.clockwise") }.help("Refresh")
            }
            if let report, report.id == selected { details(report) }
        }
        .onAppear { refresh() }
        .task(id: InspectionKey(id: selected, revision: revision)) { await inspect() }
    }

    private struct InspectionKey: Equatable {
        let id: UInt32?
        let revision: Int
    }

    private func refresh() {
        guard !isUnitTest else { return }
        choices = MacWindow.allWindows.filter { $0.layoutReason == .standard && $0.isBound }.map {
            Choice(id: $0.windowId, label: "\($0.app.name ?? $0.app.rawAppBundleId ?? "—") · \($0.nodeWorkspace?.name ?? "—") · #\($0.windowId)")
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        let preferred = [selected, focus.windowOrNil?.windowId, prevFocus?.windowOrNil?.windowId].compactMap { $0 }
        selected = preferred.first { id in choices.contains { $0.id == id } } ?? choices.first?.id
        revision += 1
    }

    private func inspect() async {
        report = nil
        guard let id = selected, let window = MacWindow.allWindowsMap[id],
              let decision = try? await window.reassess(.cancellable), let facts = window.assessment,
              !Task.isCancelled, selected == id, MacWindow.allWindowsMap[id] === window else { return }
        let actual: WindowRule.Behavior = window.parent === macosPopupWindowsContainer ? .ignore : window.isFloating ? .floating : .tiling
        report = Report(id: id, appID: window.app.rawAppBundleId, facts: facts, decision: decision,
                        actual: actual, callback: window.placementCallback,
                        canChange: window.nodeWorkspace?.isVisible == true && !window.isHiddenInCorner &&
                            window.nodeWorkspace?.windowMode == .tiling && !decision.reason.protected &&
                            !serverArgs.isReadOnly && TrayMenuModel.shared.isEnabled)
    }

    private func answer(_ value: Bool?) -> String {
        InterfaceStrings.text(value.map { $0 ? "Yes" : "No" } ?? "Unknown")
    }

    @ViewBuilder private func details(_ report: Report) -> some View {
        let info = report.facts
        let decision = report.decision
        LabeledContent("Bundle ID", value: report.appID ?? "—").textSelection(.enabled)
        LabeledContent("Window type", value: InterfaceStrings.text(info.kind.title))
        LabeledContent("AX role", value: [info.role, info.subrole].compactMap { $0 }.joined(separator: " / "))
        LabeledContent("Resizable", value: answer(info.resizable))
        LabeledContent("Fullscreen button enabled", value: answer(info.fullscreen))
        LabeledContent("Modal", value: answer(info.modal))
        LabeledContent("Current behavior", value: InterfaceStrings.text(report.actual.rawValue.capitalized))
        LabeledContent("Detection result", value: InterfaceStrings.text(decision.behavior.rawValue.capitalized))
        LabeledContent("Reason", value: InterfaceStrings.text(decision.reason.rawValue) + (decision.ruleNumber.map { " #\($0)" } ?? ""))
        if let callback = report.callback {
            LabeledContent("Placement changed by", value: "on-window-detected #\(callback)")
        }
        HStack {
            if report.canChange {
                Button(report.actual == .floating ? "Tile now" : "Float now") { change(report) }
            }
            if let appID = report.appID, !decision.reason.protected {
                Menu("Create or update rule") {
                    ForEach(WindowRule.Behavior.allCases, id: \.self) { behavior in
                        Button(LocalizedStringKey(behavior.rawValue.capitalized)) {
                            draft.text = draft.document.addingPlacement(.init(appID: appID, kind: info.kind, behavior: behavior))
                        }
                    }
                }.fixedSize()
            }
        }
    }

    private func change(_ report: Report) {
        workspaceAction {
            guard let window = MacWindow.allWindowsMap[report.id], window.app.rawAppBundleId == report.appID,
                  window.nodeWorkspace?.isVisible == true, window.nodeWorkspace?.windowMode == .tiling,
                  window.layoutReason == .standard, !window.isHiddenInCorner,
                  let decision = try await window.reassess(.cancellable), !decision.reason.protected,
                  MacWindow.allWindowsMap[report.id] === window else { return }
            resetClosedWindowsCache()
            let command = LayoutCommand(args: LayoutCmdArgs(rawArgs: [], toggleBetween: [report.actual == .floating ? .tiling : .floating]))
            _ = await command.run(.defaultEnv.withWindowId(report.id), CmdIoImpl.emptyStdinIgnoringOut)
            revision += 1
        }
    }
}
