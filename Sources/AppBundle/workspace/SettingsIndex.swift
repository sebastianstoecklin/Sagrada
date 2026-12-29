import AppKit
import Common
import SwiftUI

struct IndexedSetting: Identifiable {
    let title: String
    let section: String
    let key: String
    var id: String { section + "/" + key }
    init(_ title: String, _ key: String, _ section: String = "") {
        self.title = title; self.key = key; self.section = section
    }
}

extension SettingsPage {
    @MainActor var title: String { InterfaceStrings.text(rawValue) }
    static let gapOptions = ["inner.horizontal", "inner.vertical", "outer.left", "outer.top", "outer.right", "outer.bottom"].map {
        IndexedSetting($0.replacingOccurrences(of: ".", with: " ").capitalized, $0, "gaps")
    }

    var options: [IndexedSetting] {
        switch self {
            case .general: [
                .init("Interface language", "interface-language", "desktop"),
                .init("Start at login", "start-at-login"), .init("Automatic reload", "auto-reload-config"),
                .init("Automatically unhide apps", "automatically-unhide-macos-hidden-apps"),
                .init("Startup commands", "after-startup-command"), .init("Keyboard layout", "preset", "key-mapping"),
                .init("Quit apps with the red close button", "quit-on-red-close", "desktop"),
                .init("Only when closing the last window", "quit-only-last-window", "desktop"),
                .init("Window memory", "remember-windows", "desktop"), .init("Native tabs", "stable-tabs", "desktop"),
            ]
            case .appearance: [
                .init("Show focus border", "enabled", "borders"), .init("Border width", "width", "borders"),
                .init("Border color", "active-color", "borders"), .init("Exclude apps", "blacklist", "borders"),
                .init("Only include", "whitelist", "borders"), .init("Workspace HUD", "show-hud", "desktop"),
                .init("HUD position", "hud-at-top", "desktop"), .init("HUD duration", "hud-duration-ms", "desktop"),
            ] + Self.gapOptions
            case .workspaces: [
                .init("Default layout", "default-tiling-style"),
                .init("Orientation", "default-root-container-orientation"),
                .init("Flatten redundant containers", "enable-normalization-flatten-containers"),
                .init("Alternate nested split direction", "enable-normalization-opposite-orientation-for-nested-containers"),
                .init("Persistent workspaces", "persistent-workspaces"), .init("Scratchpad", "scratchpad-shortcuts", "desktop"),
            ]
            case .input: [
                .init("Focus follows mouse", "enabled", "focus-follows-mouse"), .init("Reverse scrolling", "enabled", "scroll-reverser"),
                .init("Vertical axis", "reverse-vertical", "scroll-reverser"), .init("Horizontal axis", "reverse-horizontal", "scroll-reverser"),
                .init("Workspace swipe", "workspace-swipe", "desktop"), .init("Skip empty workspaces", "skip-empty", "desktop"),
                .init("Reverse direction", "reverse-swipe", "desktop"),
            ]
            case .speech: [.init("Dictation", "enabled", "dictation"), .init("Language", "language", "dictation"), .init("On-device recognition only", "on-device-only", "dictation")]
            case .rules: [.init("Automatic window detection", "automatic-window-detection")]
            case .shortcuts: UtilityShortcut.allCases.map { IndexedSetting($0.title, $0.rawValue, "shortcuts") }
            default: []
        }
    }
    @MainActor func matches(_ query: String) -> Bool {
        if query.isEmpty { return true }
        let synonyms: [SettingsPage: String] = [
            .general: "Dock schließen beenden fermer quitter cerrar salir Sprache language langue idioma",
            .workspaces: "display monitor zuordnung floating tiling bildschirm anordnung kacheln dwindle scrolling",
            .status: "diagnostics cpu ram resources prozessor speicher diagnose", .tools: "screenshot capture awake schlaf bildschirmfoto",
            .rules: "app detection title callback regeln fenster titel inspector inspektor floating tiling ignore ignorieren", .tasks: "environment event actions befehlsumgebung ereignisaktionen scripts schedule automation skripte zeitplan",
            .advanced: "toml file datei quelle source backup", .speech: "microphone spracheingabe mikrofon diktat",
            .shortcuts: "keyboard keys tasten belegung hotkeys kurzbefehle tastaturbedienung",
            .appearance: "rahmen farbe vorschau icons spacing abstände gaps",
        ]
        let fields = options.flatMap { [$0.title, InterfaceStrings.text($0.title), $0.key, $0.section] }
        return ([title, rawValue, synonyms[self] ?? ""] + fields).contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct GapPreview: View {
    let document: SettingsDocument
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private func gap(_ key: String) -> CGFloat {
        let source = document.value("gaps", key, "0")
        let value = Int(source) ?? DisplayGap.decode(source)?.last?.points ?? 0
        return CGFloat(max(0, min(80, value))) * 0.4
    }
    var body: some View {
        VStack(spacing: gap("inner.vertical")) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: gap("inner.horizontal")) {
                    ForEach(0..<2, id: \.self) { column in
                        RoundedRectangle(cornerRadius: 5).fill(.white.opacity(row + column == 0 ? 0.85 : 0.45))
                    }
                }
            }
        }
        .padding(EdgeInsets(top: gap("outer.top"), leading: gap("outer.left"), bottom: gap("outer.bottom"), trailing: gap("outer.right")))
        .frame(height: 126)
        .background(LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: document.source)
        .accessibilityLabel("Spacing preview")
    }
}

@MainActor struct ResetSettingMenu: View {
    let page: SettingsPage
    @ObservedObject var draft: SettingsDraft
    var body: some View {
        Menu {
            ForEach(page.options) { setting in
                Button(LocalizedStringKey(setting.title)) { draft.reset(setting) }
                    .disabled(draft.document.field(setting.section, setting.key) == nil)
            }
        } label: { Label("Reset one setting", systemImage: "arrow.counterclockwise") }
        .fixedSize().help("Restore a single default, then Apply to save")
    }
}

extension SettingsDraft {
    func reset(_ setting: IndexedSetting) {
        do {
            let defaults = SettingsDocument(try String(contentsOf: defaultConfigUrl, encoding: .utf8))
            put(setting.section, setting.key, defaults.field(setting.section, setting.key)?.value)
        } catch { problem = error.localizedDescription }
    }
}
