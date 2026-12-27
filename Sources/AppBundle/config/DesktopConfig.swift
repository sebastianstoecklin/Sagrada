import Common

// Absent keys inherit preferences saved by earlier versions. Once configured,
// the file wins; applying settings never writes a competing defaults override.
struct DesktopConfig: ConvenienceMutable, Equatable {
    var memory, stableTabs, hud, hudTop, swipe, reverseSwipe, skipEmpty, scratchKeys: Bool?
    var hudMilliseconds: Int?
}

private let desktopParser: [String: any ParserProtocol<DesktopConfig>] = [
    "remember-windows": Parser(\.memory, upcast(parseBool)),
    "stable-tabs": Parser(\.stableTabs, upcast(parseBool)),
    "show-hud": Parser(\.hud, upcast(parseBool)),
    "hud-at-top": Parser(\.hudTop, upcast(parseBool)),
    "hud-duration-ms": Parser(\.hudMilliseconds, upcast { raw, trace in
        parseInt(raw, trace).flatMap { (500...3000).contains($0) ? .success($0) : .failure(.init(trace, "Use 500 to 3000 milliseconds")) }
    }),
    "workspace-swipe": Parser(\.swipe, upcast(parseBool)),
    "reverse-swipe": Parser(\.reverseSwipe, upcast(parseBool)),
    "skip-empty": Parser(\.skipEmpty, upcast(parseBool)),
    "scratchpad-shortcuts": Parser(\.scratchKeys, upcast(parseBool)),
]

func parseDesktop(_ raw: OrderedJson, _ trace: ConfigBacktrace, _ context: inout ConfigParserContext) -> DesktopConfig {
    parseTable(raw, DesktopConfig(), desktopParser, trace, &context)
}
