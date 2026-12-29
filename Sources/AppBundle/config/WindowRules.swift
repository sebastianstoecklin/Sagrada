import Common
import Foundation

struct WindowRule: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case all, standard, dialog, pictureInPicture = "picture-in-picture"

        var title: String {
            switch self {
                case .all: "All windows"
                case .standard: "Standard window"
                case .dialog: "Dialog"
                case .pictureInPicture: "Picture in Picture"
            }
        }
    }

    enum Behavior: String, CaseIterable, Sendable {
        case automatic, tiling, floating, ignore

        var type: AxUiElementWindowType {
            switch self {
                case .automatic: preconditionFailure("Resolve automatic placement before binding a window")
                case .tiling: .window
                case .floating: .dialog
                case .ignore: .popup
            }
        }
    }

    let appID: String
    let kind: Kind
    let behavior: Behavior

    var titlePattern: CaseInsensitiveRegex?
    var actions: Actions?

    struct Actions: Equatable, Sendable {
        let shell: Shell<any Command>
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.shell.strictEquals(rhs.shell) }
    }

    static let defaults = [Kind.dialog, .pictureInPicture].map { WindowRule(appID: "*", kind: $0, behavior: .floating) }

    func covers(appID: String?, kind: Kind) -> Bool {
        (self.appID == "*" || self.appID == appID) && (self.kind == .all || self.kind == kind)
    }

    @MainActor func matches(appID: String?, kind: Kind, title: String) -> Bool {
        covers(appID: appID, kind: kind) && (titlePattern.map { title.contains(caseInsensitiveRegex: $0) } ?? true)
    }
}

private struct RuleFields: ConvenienceMutable {
    var appID = ""
    var kind = "all"
    var behavior = ""
    var titlePattern: CaseInsensitiveRegex?
    var run: Shell<any Command>?
}

private let fields: [String: any ParserProtocol<RuleFields>] = [
    "app-id": Parser(\.appID, parseString),
    "kind": Parser(\.kind, parseString),
    "behavior": Parser(\.behavior, parseString),
    "title-regex": Parser(\.titlePattern, upcast(parseCasInsensitiveRegex)),
    "run": Parser(\.run, parseShellOfCommandsForConfig),
]

func parseWindowRules(_ raw: OrderedJson, _ trace: ConfigBacktrace, _ context: inout ConfigParserContext) -> [WindowRule] {
    guard let array = raw.asArrayOrNil else {
        context.errors.append(.init(trace, "Expected [[window-rules]] tables", preventConfigReload: true))
        return []
    }
    var rules: [WindowRule] = []
    for (index, item) in array.enumerated() {
        let path = trace + .index(index)
        let before = context.errors.count
        let rule = parseTable(item, RuleFields(), fields, path, &context)
        guard before == context.errors.count, !rule.appID.isEmpty, !rule.appID.contains(where: \.isWhitespace),
              let kind = WindowRule.Kind(rawValue: rule.kind), let behavior = WindowRule.Behavior(rawValue: rule.behavior) else {
            context.errors.append(.init(path, "Expected app-id, optional kind (all, standard, dialog, picture-in-picture) and behavior (automatic, tiling, floating, ignore)", preventConfigReload: true))
            continue
        }
        if behavior == .ignore && rule.run != nil {
            context.errors.append(.init(path, "Ignored windows cannot run actions", preventConfigReload: true))
            continue
        }
        if rules.contains(where: { $0.covers(appID: rule.appID, kind: kind) && ($0.titlePattern == nil || $0.titlePattern == rule.titlePattern) }) {
            context.errors.append(.init(path, "An earlier window rule already matches this app and kind. Place specific rules before 'all'.", preventConfigReload: true))
            continue
        }
        rules.append(WindowRule(appID: rule.appID, kind: kind, behavior: behavior, titlePattern: rule.titlePattern,
                                actions: rule.run.map(WindowRule.Actions.init)))
    }
    return rules
}
