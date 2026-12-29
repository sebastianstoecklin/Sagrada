import AppKit
import SwiftUI
import TOMLDecoder

/// Decode individual assignments with the same parser as the config loader. Never
/// split on commas: commands and quoted workspace names can contain commas.
enum SettingValues {
    static func decode(_ source: String) -> Any? {
        guard let table = try? TOMLTable(source: "value = " + source) else { return nil }
        return (try? [String: Any](table))?["value"]
    }

    static func strings(_ source: String) -> [String]? {
        if source.isEmpty { return [] }
        guard let value = decode(source) else { return nil }
        let values = value as? [Any] ?? [value]
        let strings = values.compactMap { ($0 as? String) ?? ($0 as? Int64).map(String.init) }
        return strings.count == values.count ? strings : nil
    }

    static func encode(_ items: [String], array: Bool = false) -> String {
        let quoted = items.map(SettingsDocument.quoted)
        if !array, quoted.count == 1 { return quoted[0] }
        return "[" + quoted.joined(separator: ", ") + "]"
    }
}

struct ActionChoice: Identifiable {
    let group: String
    let title: String
    let command: String
    var id: String { command }
    init(_ group: String, _ title: String, _ command: String) {
        self.group = group; self.title = title; self.command = command
    }

    static let groups = ["Layout", "Navigate", "Arrange", "Floating", "Workspaces", "System"]
    static let catalog: [ActionChoice] = {
        var choices = [
            ActionChoice("Layout", "Toggle workspace · Dwindle / Scrolling", "layout --root dwindle scrolling"),
            ActionChoice("Layout", "Toggle workspace · Tiling / Floating", "layout --root floating tiling"),
            ActionChoice("Layout", "Cycle workspace layout", "layout --root cycle"),
            ActionChoice("Layout", "Toggle window · Tiling / Floating", "layout floating tiling"),
            ActionChoice("Layout", "Float window", "layout floating"),
            ActionChoice("Layout", "Tile window", "layout tiling"),
            ActionChoice("Layout", "Rotate tiles", "layout tiles horizontal vertical"),
            ActionChoice("Layout", "Reset workspace splits", "flatten-workspace-tree"),
            ActionChoice("Layout", "Toggle full screen", "fullscreen"),
            ActionChoice("Arrange", "Grow tile by 50 points", "resize smart +50"),
            ActionChoice("Arrange", "Shrink tile by 50 points", "resize smart -50"),
            ActionChoice("Arrange", "Close all other windows", "close-all-windows-but-current"),
            ActionChoice("Workspaces", "Cycle all workspaces", "workspace --all-monitors --wrap-around next"),
            ActionChoice("Workspaces", "Cycle workspaces backwards", "workspace --all-monitors --wrap-around prev"),
            ActionChoice("Workspaces", "Return to previous workspace", "workspace-back-and-forth"),
            ActionChoice("Workspaces", "Move workspace to next display", "move-workspace-to-monitor --wrap-around next"),
            ActionChoice("System", "Reload settings", "reload-config"),
            ActionChoice("System", "Center pointer on display", "move-mouse monitor-lazy-center"),
            ActionChoice("System", "Center pointer on window", "move-mouse window-lazy-center"),
            ActionChoice("System", "Volume up", "volume up"), ActionChoice("System", "Volume down", "volume down"),
            ActionChoice("System", "Mute audio", "volume set 0"),
        ]
        for direction in ["left", "right", "up", "down"] {
            choices.append(.init("Navigate", "Focus \(direction)", "focus \(direction)"))
            choices.append(.init("Arrange", "Join with window \(direction)", "join-with \(direction)"))
            choices.append(.init("Arrange", "Swap \(direction)", "swap \(direction)"))
            choices.append(.init("Arrange", "Move \(direction)", "move \(direction)"))
        }
        for position in ["top-left", "top-right", "bottom-left", "bottom-right", "third-left", "third-center", "third-right", "left", "right", "top", "bottom", "maximize", "center", "grow", "shrink"] {
            choices.append(.init("Floating", "Floating · " + position.replacingOccurrences(of: "-", with: " ").capitalized, "float-window " + position))
        }
        return choices
    }()

    @MainActor static func describe(_ command: String) -> String {
        if let choice = catalog.first(where: { $0.command == command }) { return InterfaceStrings.text(choice.title) }
        for (prefix, title) in [("workspace ", "Switch to workspace "), ("move-node-to-workspace --focus-follows-window ", "Move & follow to workspace "), ("move-node-to-workspace ", "Move to workspace "), ("mode ", "Switch mode · ")] where command.hasPrefix(prefix) {
            return title + command.dropFirst(prefix.count)
        }
        if command.hasPrefix("exec-and-forget open ") {
            let name = String(command.dropFirst("exec-and-forget open ".count)).replacingOccurrences(of: "-na ", with: "").replacingOccurrences(of: "-a ", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            return "Open " + URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        }
        return command
    }

    @MainActor static func summary(_ commands: [String]) -> String {
        commands.map(describe).joined(separator: "  →  ")
    }
}

@MainActor struct ActionListEditor: View {
    @Binding var commands: [String]
    let document: SettingsDocument
    private var workspaces: [String] {
        let names = SettingValues.strings(document.field("", "persistent-workspaces")?.value ?? "") ?? []
        return Set(names + TrayMenuModel.shared.workspaces.map(\.name) + (1...9).map(String.init)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(commands.indices, id: \.self) { i in
                HStack {
                    Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    menu(ActionChoice.describe(commands[i])) { commands[i] = $0 }
                    if i > 0 { Button { commands.swapAt(i, i - 1) } label: { Image(systemName: "arrow.up") }.help("Run earlier") }
                    Button { commands.remove(at: i) } label: { Image(systemName: "minus.circle") }.help("Remove action")
                }
                if ActionChoice.describe(commands[i]) == commands[i] {
                    TextField("Custom Sagrada command", text: Binding(get: { commands.indices.contains(i) ? commands[i] : "" }, set: { if commands.indices.contains(i) { commands[i] = $0 } }), axis: .vertical).textFieldStyle(.roundedBorder)
                }
            }
            menu("Add action…") { commands.append($0) }.frame(maxWidth: 180)
        }
    }
    private func menu(_ label: String, select: @escaping (String) -> Void) -> some View {
        Menu(label.isEmpty ? "Custom action" : label) {
            ForEach(ActionChoice.groups, id: \.self) { group in
                Menu(group) {
                    ForEach(ActionChoice.catalog.filter { $0.group == group }) { choice in
                        Button(LocalizedStringKey(choice.title)) { select(choice.command) }
                    }
                }
            }
            ForEach(["workspace", "move-node-to-workspace", "move-node-to-workspace --focus-follows-window"], id: \.self) { command in
                Menu(command == "workspace" ? "Go to workspace" : command.contains("--") ? "Move window and follow" : "Move window to workspace") {
                    ForEach(workspaces, id: \.self) { name in Button(name) { select(command + " " + name) } }
                }
            }
            Menu("Switch shortcut mode") {
                ForEach(document.order.filter { $0.hasPrefix("mode.") && $0.hasSuffix(".binding") }, id: \.self) { mode in
                    let name = String(mode.dropFirst(5).dropLast(8))
                    Button(name.capitalized) { select("mode " + name) }
                }
            }
            Button("Open application…") {
                if let url = chooseApplication() {
                    select("exec-and-forget open '" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'")
                }
            }
            Divider()
            Button("Custom command…") { select("") }
        }.lineLimit(1)
    }
}

@MainActor func chooseApplication() -> URL? {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowedContentTypes = [.applicationBundle]
    panel.canChooseDirectories = false
    return panel.runModal() == .OK ? panel.url : nil
}
