import AppKit

// Keep the wire values used by debug-windows and the recorded AX fixtures.
enum AxUiElementWindowType: String, Sendable {
    case window, dialog, popup
}

/// The same reason codes drive the inspector, the compatibility list and diagnostics.
enum WindowReason: String, CaseIterable, Sendable {
    case sheet = "Attached sheet managed by macOS"
    case popup = "Not an independent window"
    case modal = "Modal dialog"
    case personal = "Personal rule"
    case disabled = "Automatic detection disabled"
    case resizable = "Resizable standard window"
    case fixed = "Window size is fixed"
    case fullscreenFallback = "Resize support unknown; using the fullscreen button"
    case dialog = "Nonstandard window or dialog"
    case picture = "Picture in Picture"
    case level = "Auxiliary window level in a supported app"
    case quickTerminal = "Ghostty Quick Terminal"
    case quickOpen = "Xcode Open Quickly"
    case iterm = "iTerm2 auxiliary window"
    case emacs = "Emacs child frame"
    case password = "1Password auxiliary window"
    case simulator = "iPhone Simulator"
    case photoBooth = "Photo Booth"
    case firefox = "Firefox or Zen without an enabled minimize button"
    case ghostty = "Ghostty dialog without fullscreen"
    case buttonless = "App supports tiling without a fullscreen button"
    case qute = "qutebrowser without window decorations"

    var listedBehavior: WindowRule.Behavior? {
        switch self {
            case .sheet, .popup, .level, .quickTerminal, .quickOpen, .iterm, .emacs: .ignore
            case .modal, .fixed, .dialog, .picture, .password, .simulator, .photoBooth, .firefox, .ghostty: .floating
            case .resizable, .buttonless, .qute: .tiling
            case .disabled, .personal, .fullscreenFallback: nil
        }
    }

    var protected: Bool {
        switch self {
            case .sheet, .popup, .modal, .level, .quickTerminal, .quickOpen, .iterm, .emacs: true
            default: false
        }
    }
}

struct WindowDecision: Equatable, Sendable {
    let behavior: WindowRule.Behavior
    let reason: WindowReason
    let ruleNumber: Int?

    init(_ behavior: WindowRule.Behavior, _ reason: WindowReason, ruleNumber: Int? = nil) {
        self.behavior = behavior
        self.reason = reason
        self.ruleNumber = ruleNumber
    }
}

/// Value-only snapshot. AX objects never leave the owning application's AX thread.
struct WindowAssessment: Sendable {
    let role: String?
    let subrole: String?
    let kind: WindowRule.Kind
    let modal: Bool
    let resizable: Bool?
    let fullscreen: Bool?
    let automatic: WindowDecision

    func resolve(appID: String?, rules: [WindowRule], detection: Bool) -> WindowDecision {
        if automatic.reason.protected { return automatic }
        if let index = rules.firstIndex(where: { $0.matches(appID: appID, kind: kind) }) {
            return WindowDecision(rules[index].behavior, .personal, ruleNumber: index + 1)
        }
        return detection ? automatic : WindowDecision(.tiling, .disabled)
    }
}

extension KnownBundleId {
    static let buttonlessApps: Set<Self> = [.gimp, .chrome, .activityMonitor, .alacritty, .kitty, .wezterm,
                                            .qutebrowser, .iterm2, .emacs, .vscode, .vscodium, .steam]
    static let levelSensitiveApps: Set<Self> = [.slack, .chrome, .braveBrowser, .screenstudio, .cleanshotx,
                                                .iterm2, .outlook, .codex, .wisprFlow]
}

extension AxUiElementMock {
    func assessWindow(axApp: AxUiElementMock, bundleID: String?, policy: NSApplication.ActivationPolicy,
                      level: MacOsWindowLevel?, resizable: Bool?) -> WindowAssessment {
        let id = bundleID.flatMap(KnownBundleId.init(rawValue:))
        let role = get(Ax.roleAttr)
        let subrole = get(Ax.subroleAttr)
        let modal = get(Ax.modalAttr) == true
        let pip = role == kAXWindowRole && subrole == kAXStandardWindowSubrole && level == .alwaysOnTopWindow &&
            (id?.isFirefox == true || id == .chrome || id == .braveBrowser || bundleID == "com.microsoft.edgemac" || bundleID == "com.apple.Safari") &&
            ["picture-in-picture", "picture in picture", "bild-in-bild", "bild im bild", "image dans l’image", "imagen en imagen", "imagen dentro de imagen"]
                .contains(get(Ax.titleAttr)?.lowercased() ?? "")
        let kind: WindowRule.Kind = modal ? .dialog : pip ? .pictureInPicture :
            (subrole == kAXStandardWindowSubrole || id == .qutebrowser ? .standard : .dialog)
        let fullscreen = get(Ax.fullscreenButtonAttr)?.get(Ax.enabledAttr)
        let decision: WindowDecision
        if let reason = exclusion(axApp: axApp, id, policy, level, pictureInPicture: pip) {
            decision = WindowDecision(.ignore, reason)
        } else if modal {
            decision = WindowDecision(.floating, .modal)
        } else if pip {
            decision = WindowDecision(.floating, .picture)
        } else {
            decision = placement(id, level, subrole: subrole, fullscreen: fullscreen, resizable: resizable)
        }
        return WindowAssessment(role: role, subrole: subrole, kind: kind, modal: modal,
                                resizable: resizable, fullscreen: fullscreen, automatic: decision)
    }

    private func placement(_ id: KnownBundleId?, _ level: MacOsWindowLevel?, subrole: String?,
                           fullscreen: Bool?, resizable: Bool?) -> WindowDecision {
        if id == ._1password && level != .normalWindow { return .init(.floating, .password) }
        if id == .iphonesimulator { return .init(.floating, .simulator) }
        if subrole != kAXStandardWindowSubrole {
            return id == .qutebrowser ? .init(.tiling, .qute) : .init(.floating, .dialog)
        }
        if id?.isFirefox == true && get(Ax.minimizeButtonAttr)?.get(Ax.enabledAttr) != true { return .init(.floating, .firefox) }
        if id == .photoBooth { return .init(.floating, .photoBooth) }
        if id == .ghostty && fullscreen != true && get(Ax.closeButtonAttr)?.get(Ax.enabledAttr) == true {
            return .init(.floating, .ghostty)
        }
        if let resizable { return resizable ? .init(.tiling, .resizable) : .init(.floating, .fixed) }
        // Missing or disabled fullscreen controls are only a last resort when
        // the accessibility server cannot tell us whether AXSize is writable.
        if fullscreen != true, let id, id == .ghostty || KnownBundleId.buttonlessApps.contains(id) {
            return .init(.tiling, .buttonless)
        }
        return .init(fullscreen == true ? .tiling : .floating, .fullscreenFallback)
    }

    /// Structural exclusions are never promoted to tiles by an app-wide rule.
    private func exclusion(axApp: AxUiElementMock, _ id: KnownBundleId?, _ policy: NSApplication.ActivationPolicy,
                           _ level: MacOsWindowLevel?, pictureInPicture: Bool = false) -> WindowReason? {
        if get(Ax.roleAttr) == kAXSheetRole { return .sheet }
        if !pictureInPicture, level != .normalWindow, let id, id.isFirefox || KnownBundleId.levelSensitiveApps.contains(id) { return .level }
        if id == .ghostty && get(Ax.identifierAttr) == "com.mitchellh.ghostty.quickTerminal" { return .quickTerminal }
        if id == .xcode && get(Ax.identifierAttr) == "open_quickly" { return .quickOpen }
        if id == .iterm2 && get(Ax.fullscreenButtonAttr) == nil { return .iterm }
        if policy == .accessory && get(Ax.closeButtonAttr) == nil && id != .steam { return .popup }
        let subrole = get(Ax.subroleAttr)
        if id == .emacs && subrole == kAXFloatingWindowSubrole { return .emacs }
        if subrole == kAXStandardWindowSubrole { return nil }
        lazy var hasButtons = get(Ax.closeButtonAttr) != nil || get(Ax.fullscreenButtonAttr) != nil ||
            get(Ax.zoomButtonAttr) != nil || get(Ax.minimizeButtonAttr) != nil
        lazy var focused = axApp.get(Ax.focusedWindowAttr)?.windowId == containingWindowId()
        if id?.isFirefox == true {
            return hasButtons || get(Ax.isFocused) == true || get(Ax.isMainAttr) == true || focused ? nil : .popup
        }
        guard subrole == kAXDialogSubrole || subrole == kAXFloatingWindowSubrole || (id == .finder && subrole == "Quick Look") else { return .popup }
        if !hasButtons && get(Ax.isFocused) == false && get(Ax.isMainAttr) == false && !focused {
            let title = get(Ax.titleAttr) ?? ""
            if title.isEmpty || title == "Window" { return .popup }
        }
        return nil
    }

    // Preserve the upstream diagnostic fields for comparison with the AX dump
    // corpus. Those captures do not contain the live AXSize writability probe.
    func isDialogHeuristic(_ id: KnownBundleId?, _ level: MacOsWindowLevel?) -> Bool {
        get(Ax.modalAttr) == true || placement(id, level, subrole: get(Ax.subroleAttr),
            fullscreen: get(Ax.fullscreenButtonAttr)?.get(Ax.enabledAttr), resizable: nil).behavior == .floating
    }

    func getWindowType(axApp: AxUiElementMock, _ id: KnownBundleId?, _ policy: NSApplication.ActivationPolicy,
                       _ level: MacOsWindowLevel?) -> AxUiElementWindowType {
        assessWindow(axApp: axApp, bundleID: id?.rawValue, policy: policy, level: level, resizable: nil).automatic.behavior.type
    }
}
