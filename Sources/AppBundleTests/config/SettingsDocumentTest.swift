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

    func testStructuredValuesPreserveQuotedActionsAndDisplayOverrides() throws {
        let actions = ["exec-and-forget echo 'one, two' # three", "mode main"]
        XCTAssertEqual(SettingValues.strings(SettingValues.encode(actions)), actions)
        XCTAssertEqual(SettingValues.strings("[\n 'focus left', # ignored\n 'focus right',\n]"), ["focus left", "focus right"])
        XCTAssertEqual(SettingValues.strings("['secondary', 1]"), ["secondary", "1"])
        XCTAssertEqual(SettingValues.strings("'layout floating'"), ["layout floating"])
        XCTAssertNil(SettingValues.strings("{unknown = true}"))
        let gaps = try XCTUnwrap(DisplayGap.decode("[{ monitor.'Built-in Retina' = 12 }, { monitor.secondary = 8 }, 4]"))
        XCTAssertEqual(gaps.map(\.points), [12, 8, 4])
        let raw = DisplayGap.encode(gaps)
        XCTAssertEqual(DisplayGap.decode(raw)?.map(\.display), ["Built-in Retina", "secondary", ""])
        XCTAssertTrue(parseConfig("config-version = 2\n[gaps]\nouter.top = " + raw).errors.isEmpty)
    }

    func testDesktopSettingsAndOverviewRoundTrip() {
        let draft = SettingsDraft()
        draft.text = "config-version = 2\n# keep this comment\n[borders]\nwidth = 2 # width\n"
        draft.put("desktop", "hud-duration-ms", "1700")
        draft.put("desktop", "workspace-swipe", "true")
        draft.put("desktop", "scratchpad-shortcuts", "false")
        draft.put("borders", "width", "4")
        let parsed = parseConfig(draft.text)
        XCTAssertTrue(parsed.errors.isEmpty)
        XCTAssertEqual(parsed.config.desktop.hudMilliseconds, 1700)
        XCTAssertEqual(parsed.config.desktop.swipe, true)
        XCTAssertEqual(parsed.config.desktop.scratchKeys, false)
        XCTAssertEqual(parsed.config.borders.width, 4)
        XCTAssertTrue(draft.text.contains("width = 4 # width"))
        XCTAssertEqual(parsed.config.shortcuts[.overview], "cmd-alt-k")
        draft.put("shortcuts", "shortcut-overview", "'none'")
        XCTAssertNil(parseConfig(draft.text).config.shortcuts.resolved(.overview, unlessBound: [:]))
        draft.put("desktop", "hud-duration-ms", "3001")
        XCTAssertFalse(parseConfig(draft.text).errors.isEmpty)
    }

    func testActionCatalogIsValid() {
        for choice in ActionChoice.catalog {
            let parsed = parseConfig("config-version = 2\n[mode.main.binding]\nalt-a = " + SettingValues.encode([choice.command]))
            XCTAssertTrue(parsed.errors.isEmpty, "\(choice.command): \(parsed.errors)")
        }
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

    func testExternalChangesRefreshOnlyCleanDrafts() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let first = "config-version = 2\n[borders]\nwidth = 2"
        let next = first + "\n# external"
        try Data(first.utf8).write(to: file)
        let draft = SettingsDraft()
        draft.load(from: file)
        XCTAssertEqual(draft.text, first)
        try Data(next.utf8).write(to: file, options: .atomic)
        draft.refreshFromDisk()
        XCTAssertEqual(draft.text, next)
        XCTAssertFalse(draft.dirty)
        draft.editingSheet = true
        try Data(first.utf8).write(to: file, options: .atomic)
        draft.refreshFromDisk()
        XCTAssertEqual(draft.text, next)
        draft.put("borders", "width", "5")
        draft.editingSheet = false
        draft.refreshFromDisk()
        XCTAssertNotNil(draft.problem)
        XCTAssertEqual(draft.document.value("borders", "width"), "5")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), first)
    }

    func testExternalEditorCreatesDefaultsOnlyWhenNeeded() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("sagrada.toml")
        let draft = SettingsDraft()
        draft.load(from: file)
        XCTAssertTrue(draft.canOpenExternally)
        XCTAssertEqual(try draft.prepareForExternalEditing(), file)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: defaultConfigUrl))
        let external = "config-version = 2\n# external"
        try Data(external.utf8).write(to: file, options: .atomic)
        XCTAssertEqual(try draft.prepareForExternalEditing(), file)
        XCTAssertEqual(draft.text, external)
        draft.put("borders", "width", "3")
        XCTAssertFalse(draft.canOpenExternally)
        XCTAssertThrowsError(try draft.prepareForExternalEditing())
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), external)
        draft.load(from: file)
        try FileManager.default.removeItem(at: file)
        XCTAssertThrowsError(try draft.prepareForExternalEditing())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testBackupAndConcurrentEditProtection() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "test.toml")
        try SettingsDraft.write("first", to: file, expected: nil)
        XCTAssertThrowsError(try PrivateFile.write(Data("other".utf8), to: file, replace: false))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        try SettingsDraft.write("second", to: file, expected: Data("first".utf8))
        for path in [file, file.appendingPathExtension("sagrada-backup")] {
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: path.path)[.posixPermissions] as? Int, 0o600)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
        XCTAssertThrowsError(try SettingsDraft.write("lost", to: file, expected: Data("first".utf8)))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "second")
        XCTAssertEqual(try String(contentsOf: file.appendingPathExtension("sagrada-backup"), encoding: .utf8), "first")
    }

    func testReadOnlyQueryClassification() {
        for query in [["list-workspaces", "--focused"], ["list-modes", "--current"], ["config", "--config-path"]] {
            guard let command = parseCommand(query).cmdOrNil else { XCTFail("Invalid query: \(query)"); continue }
            XCTAssertTrue(isSnapshotQuery(command.args))
        }
        XCTAssertFalse(isSnapshotQuery(ReloadConfigCmdArgs(rawArgs: [])))
        XCTAssertFalse(isSnapshotQuery(FocusCmdArgs(rawArgs: [], windowId: 1)))
    }

    func testSystemStatusAndSettingsIndex() {
        let before = UsageSample(uptime: 0, cpu: 1_000_000_000, bytes: 42)
        let after = UsageSample(uptime: 2, cpu: 1_500_000_000, bytes: 42)
        XCTAssertEqual(after.percent(since: before), 25)
        XCTAssertNil(before.percent(since: before))
        XCTAssertTrue(SettingsPage.status.matches("CPU"))
        XCTAssertTrue(SettingsPage.appearance.matches("Rahmen"))
        XCTAssertTrue(SettingsPage.speech.matches("microphone"))
        XCTAssertGreaterThan(UsageSample.current().bytes, 0)
    }

    func testLayoutAndGapSettingsAreIndexedOnTheirNewPages() {
        XCTAssertFalse(SettingsPage.allCases.contains { $0.rawValue == "Layout" })
        let gaps = SettingsPage.appearance.options.filter { $0.section == "gaps" }
        XCTAssertEqual(gaps.count, 6)
        XCTAssertFalse(SettingsPage.workspaces.options.contains { $0.section == "gaps" })
        for key in ["default-tiling-style", "default-root-container-orientation", "enable-normalization-flatten-containers",
                    "enable-normalization-opposite-orientation-for-nested-containers"] {
            XCTAssertEqual(SettingsPage.allCases.filter { $0.options.contains { $0.key == key } }, [.workspaces])
        }
        XCTAssertTrue(SettingsPage.appearance.matches("Abstände"))
        XCTAssertTrue(SettingsPage.workspaces.matches("Anordnung"))
        XCTAssertTrue(SettingsPage.shortcuts.matches("Kurzbefehle"))
        XCTAssertTrue(SettingsPage.shortcuts.matches("Tastaturbedienung"))
    }

    func testOffscreenHUDAndSettingsLayout() throws {
        _ = NSApplication.shared
        let hud = NSHostingView(rootView: WorkspaceHUD(items: (1...5).map { .init(id: String($0), occupied: $0 == 1) }, selected: "2", arrangement: .dwindle, count: 2))
        XCTAssertGreaterThan(hud.fittingSize.width, 180)
        XCTAssertEqual(hud.fittingSize.width, 488, accuracy: 1)
        XCTAssertLessThan(hud.fittingSize.height, 95)
        let draft = SettingsDraft()
        draft.text = try String(contentsOf: getDefaultConfigUrlFromProject(), encoding: .utf8)
        let guide = NSHostingView(rootView: ShortcutGuide())
        guide.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        guide.layoutSubtreeIfNeeded()
        XCTAssertFalse(guide.subviews.isEmpty)
        let host = NSHostingView(rootView: WorkspaceSettings(settings: WorkspacePreferences.shared, draft: draft))
        host.frame = CGRect(x: 0, y: 0, width: 940, height: 660)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 700)
        for page in SettingsPage.allCases {
            let pane: AnyView
            switch page {
                case .advanced: pane = AnyView(ConfigurationPane(draft: draft))
                case .status: pane = AnyView(SystemStatus(draft: draft))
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
