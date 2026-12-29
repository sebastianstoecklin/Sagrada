public struct LayoutCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    fileprivate init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .layout,
        help: layout_help_generated,
        flags: [
            "--window-id": windowIdSubArgParser(),
            "--workspace": workspaceSubArgParser(),
            "--root": trueBoolFlag(\.root),
            "--fail-if-noop": trueBoolFlag(\.failIfNoop),
            "--for-next-detected-window": trueBoolFlag(\.forNextDetectedWindow),
        ],
        posArgs: [newMandatoryPosArgParser(\.toggleBetween, parseToggleBetween, placeholder: LayoutDescription.unionLiteral)],
        conflictingOptions: [
            ["--window-id", "--workspace"],

            // todo introduce a flagsAllowlist primitive
            ["--for-next-detected-window", "--window-id"],
            ["--for-next-detected-window", "--workspace"],
            ["--for-next-detected-window", "--root"],
            ["--for-next-detected-window", "--fail-if-noop"],
        ],
    )

    public var toggleBetween: Lateinit<[LayoutDescription]> = .uninitialized

    public init(rawArgs: [String], toggleBetween: [LayoutDescription]) {
        self.commonState = .init(rawArgs.slice)
        self.toggleBetween = .initialized(toggleBetween)
    }

    public enum LayoutDescription: String, CaseIterable, Equatable, Sendable, AeroAny {
        case dwindle, scrolling, cycle
        case tiles
        case horizontal, vertical
        case h_tiles, v_tiles
        case tiling, floating
    }

    public var root: Bool = false
    public var failIfNoop: Bool = false
    public var forNextDetectedWindow: Bool = false
}

public let layoutCommandRootFlagIncompatibilityMsg = "layout command: --root cannot mix tiling|floating with tree layouts"
public let layoutCommandForNextDetectedWindowFlagIncompatibilityMsg =
    "layout command: --for-next-detected-window allows only one tiling|floating <target-layout> argument"

private func parseToggleBetween(input: PosArgParserInput) -> ParsedCliArgs<[LayoutCmdArgs.LayoutDescription]> {
    let args = input.nonFlagArgs()

    var result: [LayoutCmdArgs.LayoutDescription] = []
    var i = 0
    for arg in args {
        if let layout = arg.parseLayoutDescription() {
            result.append(layout)
        } else {
            return .fail(
                "Can't parse '\(arg)'\nPossible values: \(LayoutCmdArgs.LayoutDescription.unionLiteral)",
                advanceBy: i + 1,
            )
        }
        i += 1
    }

    return .succ(result, advanceBy: args.count)
}

func parseLayoutCmdArgs(_ args: StrArrSlice) -> ParsedCmd<LayoutCmdArgs> {
    parseSpecificCmdArgs(LayoutCmdArgs(rawArgs: args), args)
        .map {
            check(!$0.toggleBetween.val.isEmpty)
            return $0
        }
        .filter("Use layout --root cycle without other layout types") { args in
            !args.toggleBetween.val.contains(.cycle) || (args.root && args.toggleBetween.val.count == 1)
        }
        .filter("Use layout --root dwindle|scrolling without other layout types") { args in
            let styles = args.toggleBetween.val.filter { $0 == .dwindle || $0 == .scrolling }
            return styles.isEmpty || (args.root && styles.count == args.toggleBetween.val.count)
        }
        .filter(layoutCommandRootFlagIncompatibilityMsg) { cmdArgs in
            let policyArgs = cmdArgs.toggleBetween.val.filter { $0 == .tiling || $0 == .floating }
            return !cmdArgs.root || policyArgs.isEmpty || policyArgs.count == cmdArgs.toggleBetween.val.count
        }
        .filter(layoutCommandForNextDetectedWindowFlagIncompatibilityMsg) { cmdArgs in
            !cmdArgs.forNextDetectedWindow || true == cmdArgs.toggleBetween.val.singleOrNil()?.then {
                switch $0 {
                    case .floating, .tiling: true
                    case .dwindle, .scrolling, .cycle, .h_tiles, .horizontal, .tiles, .v_tiles, .vertical: false
                }
            }
        }
        .filter("--workspace flag requires using an explicit --root flag") { ($0.workspaceName != nil).implies($0.root) }
        .filter("--fail-if-noop allows only one <target-layout> argument") { $0.failIfNoop.implies($0.toggleBetween.val.count == 1) }
}

extension String {
    fileprivate func parseLayoutDescription() -> LayoutCmdArgs.LayoutDescription? {
        if let parsed = LayoutCmdArgs.LayoutDescription(rawValue: self) {
            return parsed
        } else if self == "list" || self == "accordion" {
            return .tiles
        } else if self == "h_list" || self == "h_accordion" {
            return .h_tiles
        } else if self == "v_list" || self == "v_accordion" {
            return .v_tiles
        }
        return nil
    }
}
