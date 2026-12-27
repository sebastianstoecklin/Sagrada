import AppKit
import Common
import HotKey
import SwiftUI

@MainActor
final class Screenshots: ObservableObject {
    static let shared = Screenshots()

    enum Capture: String, CaseIterable, Identifiable {
        case screen = "Entire screen"
        case selection = "Selection / window…"
        case controls = "Capture / record…"
        var id: Self { self }

        var symbolicHotkeyID: String {
            switch self {
                case .screen: "28"
                case .selection: "30"
                case .controls: "184"
            }
        }

        var defaultKeyCode: CGKeyCode {
            switch self {
                case .screen: 20 // ANSI 3
                case .selection: 21 // ANSI 4
                case .controls: 23 // ANSI 5
            }
        }

        func shortcut(in settings: [String: Any]) -> Shortcut? {
            guard let value = settings[symbolicHotkeyID] else {
                return Shortcut(keyCode: defaultKeyCode, flags: [.maskCommand, .maskShift])
            }
            guard let entry = value as? [String: Any], entry["enabled"] as? Bool == true,
                  let definition = entry["value"] as? [String: Any], definition["type"] as? String == "standard",
                  let parameters = definition["parameters"] as? [Int], parameters.count == 3,
                  let keyCode = CGKeyCode(exactly: parameters[1]), keyCode < 128,
                  let modifiers = UInt64(exactly: parameters[2]) else { return nil }
            return Shortcut(keyCode: keyCode, flags: CGEventFlags(rawValue: modifiers))
        }
    }

    struct Shortcut: Equatable {
        let keyCode: CGKeyCode
        let flags: CGEventFlags
    }

    @Published private var messageKey: String?
    private var errorDetail: String?
    var errorMessage: String? {
        guard let messageKey else { return nil }
        return InterfaceStrings.text(messageKey) + (errorDetail.map { ": " + $0 } ?? "")
    }
    private var aliases: [(Shortcut, HotKey)] = []

    static let remapTitle = "Set macOS Screenshot Shortcuts to ⌃⇧3/4/5"

    func remapToControlShift() {
        errorDetail = nil
        do {
            messageKey = try ScreenshotShortcutSettings.applyControlShift()
        } catch {
            errorDetail = error.localizedDescription
            messageKey = "Could not set macOS screenshot shortcuts"
        }
    }

    func start(bindings: [String: HotkeyBinding]) {
        guard !isUnitTest, aliases.isEmpty else { return }
        let settings = ScreenshotShortcutSettings.read()
        let native = Capture.allCases.compactMap { $0.shortcut(in: settings) }
        for (action, capture) in zip([UtilityShortcut.screen, .selection, .controls], Capture.allCases) {
            guard let (flags, key) = config.shortcuts.resolved(action, unlessBound: bindings) else { continue }
            let shortcut = Shortcut(keyCode: CGKeyCode(key.carbonKeyCode), flags: CGEventFlags(rawValue: UInt64(flags.rawValue)))
            guard !native.contains(shortcut) else { continue }
            let hotkey = HotKey(key: key, modifiers: flags, keyDownHandler: {
                Screenshots.shared.capture(capture)
            })
            aliases.append((shortcut, hotkey))
        }
    }

    func shutdown() {
        for (_, hotkey) in aliases { hotkey.isPaused = true }
        aliases.removeAll()
    }

    func capture(_ capture: Capture) {
        errorDetail = nil
        guard let shortcut = capture.shortcut(in: ScreenshotShortcutSettings.read()) else {
            messageKey = "Enable this shortcut in System Settings → Keyboard → Keyboard Shortcuts → Screenshots."
            return
        }
        guard CGPreflightPostEventAccess() else {
            messageKey = "Allow Sagrada in System Settings → Privacy & Security → Accessibility to trigger shortcuts from the menu."
            return
        }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false) else {
            messageKey = "Could not trigger the macOS screenshot shortcut."
            return
        }
        // If macOS was configured to use an alias after app startup, don't
        // intercept the synthetic event and trigger this handler recursively.
        for (alias, key) in aliases where alias == shortcut { key.isPaused = true }
        down.flags = shortcut.flags
        up.flags = shortcut.flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        messageKey = nil
    }

    func captureAfterMenuCloses(_ capture: Capture) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            self.capture(capture)
        }
    }
}

struct ScreenshotsMenu: View {
    @ObservedObject private var screenshots = Screenshots.shared

    var body: some View {
        Menu("Screenshots") {
            ForEach(Screenshots.Capture.allCases) { capture in
                Button(LocalizedStringKey(capture.rawValue)) { screenshots.captureAfterMenuCloses(capture) }
            }
            if let error = screenshots.errorMessage {
                Divider()
                Text(error)
            }
        }
    }
}
