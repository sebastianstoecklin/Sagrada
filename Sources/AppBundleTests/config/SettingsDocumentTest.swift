@testable import AppBundle
import AppKit
import Common
import SwiftUI
import XCTest

@MainActor final class SettingsDocumentTest: XCTestCase {
    func testPreservesMultilineCommandsCommentsAndOtherModes() throws {
        let source = """
        config-version = 2
        [mode.main.binding]
            alt-a = [
                'exec-and-forget echo "#[]"', # ignored ]
                'focus left'
            ] # keep
            cmd-g = '''exec-and-forget echo '
        [not-a-table]
        key = 123
        ' '''
        [mode.service.binding]
            alt-a = 'mode main'
        """
        let doc = SettingsDocument(source)
        XCTAssertEqual(doc.order, ["mode.main.binding", "mode.service.binding"])
        XCTAssertEqual(doc.fields.count, 4)
        let changed = doc.edited("mode.main.binding", "alt-a", "'focus up'", rename: "ctrl-a")
        XCTAssertTrue(changed.contains("    ctrl-a = 'focus up' # keep"))
        XCTAssertTrue(changed.contains("alt-a = 'mode main'"))
        XCTAssertTrue(changed.contains("[not-a-table]\nkey = 123"))
        XCTAssertFalse(changed.contains("ignored ]"))
    }

    func testBundledSettingsAndAllShortcutModesRoundTrip() throws {
        let source = try String(contentsOf: getDefaultConfigUrlFromProject(), encoding: .utf8)
        let doc = SettingsDocument(source)
        XCTAssertEqual(doc.source, source)
        XCTAssertEqual(doc.value("borders", "width"), "2")
        let changed = doc.edited("gaps", "inner.horizontal", "7")
        let parsed = parseConfig(changed)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        for (mode, entry) in parsed.config.modes {
            XCTAssertEqual(doc.fields.filter { $0.section == "mode.\(mode).binding" }.count, entry.bindings.count)
        }
        XCTAssertEqual(parsed.config.shortcuts[.dictation], "alt-space")
        XCTAssertTrue(changed.contains("inner.horizontal = 7"))
    }

    func testTablesAndRepeatedJobs() {
        let original = "config-version = 2\r\n[[tasks]]\r\nname = 'One'\r\nscript = '/bin/true'\r\n[[tasks]]\r\nname = 'Two'\r\nscript = '/bin/true'\r\n"
        var doc = SettingsDocument(original)
        doc = SettingsDocument(doc.edited("tasks#2", "schedule", "'daily 20:00'"))
        XCTAssertNil(doc.field("tasks#1", "schedule"))
        doc = SettingsDocument(doc.removingTable("tasks#1"))
        doc = SettingsDocument(doc.edited("dictation", "language", "'de-DE'"))
        doc = SettingsDocument(doc.edited("", "start-at-login", "false"))
        XCTAssertEqual(doc.value("tasks#1", "name"), "Two")
        XCTAssertEqual(doc.value("tasks#1", "schedule"), "daily 20:00")
        XCTAssertEqual(doc.value("dictation", "language"), "de-DE")
        XCTAssertEqual(doc.newline, "\r\n")
        XCTAssertTrue(parseConfig(doc.source).errors.isEmpty)
    }

    func testShortcutValidationAndPrecedence() {
        let valid = parseConfig("config-version = 2\n[shortcuts]\ndictation = 'ctrl-d'\nscratchpad = 'none'\n[mode.main.binding]\nctrl-d = 'focus down'")
        XCTAssertTrue(valid.errors.isEmpty)
        XCTAssertNil(valid.config.shortcuts.resolved(.scratchpad, unlessBound: [:]))
        XCTAssertNotNil(valid.config.shortcuts.resolved(.dictation, unlessBound: [:]))
        XCTAssertNil(valid.config.shortcuts.resolved(.dictation, unlessBound: valid.config.modes[mainModeId]?.bindings ?? [:]))
        for key in ["ctrl-alt-backtick", "shift-alt-3", "a", "bogus-space"] {
            let result = parseConfig("config-version = 2\n[shortcuts]\ndictation = '\(key)'")
            XCTAssertFalse(result.allowReloadConfig, key)
        }
        XCTAssertEqual(ShortcutSettings.pretty("cmd-shift-left"), "⌘⇧←")
    }

    func testBackupAndConcurrentEditProtection() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "test.toml")
        try SettingsDraft.write("first", to: file, expected: nil)
        try SettingsDraft.write("second", to: file, expected: Data("first".utf8))
        XCTAssertThrowsError(try SettingsDraft.write("lost", to: file, expected: Data("first".utf8)))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "second")
        XCTAssertEqual(try String(contentsOf: file.appendingPathExtension("sagrada-backup"), encoding: .utf8), "first")
    }

    func testOffscreenHUDAndSettingsLayout() throws {
        _ = NSApplication.shared
        let hud = NSHostingView(rootView: WorkspaceHUD(items: (1...5).map { .init(id: String($0), occupied: $0 == 1) }, selected: "2", floating: false, count: 2))
        XCTAssertGreaterThan(hud.fittingSize.width, 180)
        XCTAssertLessThan(hud.fittingSize.width, 450)
        XCTAssertLessThan(hud.fittingSize.height, 95)
        let draft = SettingsDraft()
        draft.text = try String(contentsOf: getDefaultConfigUrlFromProject(), encoding: .utf8)
        let host = NSHostingView(rootView: WorkspaceSettings(settings: WorkspacePreferences.shared, draft: draft))
        host.frame = CGRect(x: 0, y: 0, width: 940, height: 660)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 700)
        for page in SettingsPage.allCases {
            let pane: AnyView
            switch page {
                case .advanced: pane = AnyView(ConfigurationEditor(draft: draft))
                case .shortcuts: pane = AnyView(ShortcutSettings(draft: draft))
                default: pane = AnyView(SettingsPane(page: page, settings: WorkspacePreferences.shared, draft: draft))
            }
            let surface = NSHostingView(rootView: pane)
            surface.frame = CGRect(x: 0, y: 0, width: 630, height: 580)
            surface.layoutSubtreeIfNeeded()
            XCTAssertFalse(surface.subviews.isEmpty, page.rawValue)
        }
    }
}
