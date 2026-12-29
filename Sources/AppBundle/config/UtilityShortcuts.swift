import AppKit
import Common
import HotKey

enum UtilityShortcut: String, CaseIterable, Sendable {
    case overview = "shortcut-overview", windowRule = "window-rule"
    case dictation, scratchpad, store = "store-scratchpad", screen = "screenshot-screen", selection = "screenshot-selection", controls = "screenshot-controls"
    var title: String {
        switch self {
            case .overview: "Show keyboard shortcuts"
            case .windowRule: "Create rule for focused window"
            case .dictation: "Dictate · hold or double-tap"
            case .scratchpad: "Show or hide scratchpad"
            case .store: "Store focused window"
            case .screen: "Capture entire screen"
            case .selection: "Capture selection"
            case .controls: "Screenshot controls"
        }
    }
    var standard: String {
        switch self {
            case .overview: "cmd-alt-k"
            case .windowRule: "none"
            case .dictation: "alt-space"
            case .scratchpad: "ctrl-alt-backtick"
            case .store: "ctrl-alt-shift-backtick"
            case .screen: "alt-shift-3"
            case .selection: "alt-shift-4"
            case .controls: "alt-shift-5"
        }
    }
}

struct UtilityShortcuts: ConvenienceMutable {
    var values: [UtilityShortcut: String] = [:]
    subscript(action: UtilityShortcut) -> String { values[action] ?? action.standard }

    func resolved(_ action: UtilityShortcut, unlessBound bindings: [String: HotkeyBinding]) -> (NSEvent.ModifierFlags, Key)? {
        guard let (flags, code) = try? parseBinding(self[action], .emptyRoot, keyNotationToKeyCode).get(),
              !bindings.values.contains(where: { $0.keyCode == code && $0.modifiers == flags }) else { return nil }
        return (flags, code)
    }
}

func parseUtilityShortcuts(_ raw: OrderedJson, _ trace: ConfigBacktrace, _ context: inout ConfigParserContext) -> UtilityShortcuts {
    var result = UtilityShortcuts()
    guard let table = raw.asDictOrNil else {
        context.errors.append(.init(trace, "Expected a table", preventConfigReload: true))
        return result
    }
    for (name, value) in table {
        guard let action = UtilityShortcut(rawValue: name), let text = value.asStringOrNil else {
            context.errors.append(.init(trace + .key(name), "Unknown shortcut or invalid string", preventConfigReload: true))
            continue
        }
        result.values[action] = text
    }
    var seen = Set<String>()
    for action in UtilityShortcut.allCases where result[action] != "none" {
        guard let (flags, code) = result.resolved(action, unlessBound: [:]), !flags.isEmpty,
              seen.insert("\(flags.rawValue):\(code.carbonKeyCode)").inserted else {
            context.errors.append(.init(trace + .key(action.rawValue), "Invalid or duplicate shortcut. Include a modifier or use 'none'.", preventConfigReload: true))
            continue
        }
    }
    return result
}
