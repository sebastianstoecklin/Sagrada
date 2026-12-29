@testable import AppBundle
import AppKit
import XCTest

@MainActor final class WindowRulesTest: XCTestCase {
    private let app = "com.example.Editor"
    private let standard: [String: Json] = ["AXRole": .string(kAXWindowRole), "AXSubrole": .string(kAXStandardWindowSubrole)]

    func testResizeSupportBeatsFullscreenButton() {
        let movable = standard.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: true)
        XCTAssertEqual(movable.automatic, WindowDecision(.tiling, .resizable))
        var fixed = standard
        fixed["AXFullScreenButton"] = .dict(["AXEnabled": .bool(true)])
        XCTAssertEqual(fixed.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: false).automatic,
                       WindowDecision(.floating, .fixed))
        XCTAssertEqual(fixed.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: nil).automatic,
                       WindowDecision(.tiling, .fullscreenFallback))
    }

    func testSystemExclusionsAndModalProtectionWinEvenWhenDetectionIsOff() {
        var panel = standard
        panel["AXModal"] = .bool(true)
        let rules = [WindowRule(appID: app, kind: .all, behavior: .tiling)]
        for (role, expected) in [(kAXWindowRole, WindowDecision(.floating, .modal)), (kAXSheetRole, WindowDecision(.ignore, .sheet))] {
            panel["AXRole"] = .string(role)
            let facts = panel.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: true)
            XCTAssertEqual(facts.resolve(appID: app, rules: rules, detection: false), expected)
        }
    }

    func testPersonalRulesOverrideCompatibilityAndSupportIgnore() {
        let id = KnownBundleId.photoBooth.rawValue
        let facts = standard.assessWindow(axApp: [:], bundleID: id, policy: .regular, level: .normalWindow, resizable: true)
        XCTAssertEqual(facts.automatic, WindowDecision(.tiling, .resizable))
        let rules = [WindowRule(appID: id, kind: .dialog, behavior: .floating), WindowRule(appID: id, kind: .all, behavior: .ignore)]
        XCTAssertEqual(facts.resolve(appID: id, rules: rules, detection: true), WindowDecision(.ignore, .personal, ruleNumber: 2))
        XCTAssertEqual(facts.resolve(appID: id, rules: [], detection: false), WindowDecision(.tiling, .disabled))
        XCTAssertEqual(facts.resolve(appID: id, rules: rules, detection: false).behavior, .ignore)
    }

    func testStandardWindowsUseTheSameFallbackRegardlessOfApp() {
        for id in [KnownBundleId.photoBooth, .iphonesimulator, .chrome, .gimp, .mozillaFirefox, .zenBrowser] {
            for resize: Bool? in [true, false, nil] {
                let facts = standard.assessWindow(axApp: [:], bundleID: id.rawValue, policy: .regular, level: .normalWindow, resizable: resize)
                XCTAssertEqual(facts.automatic.behavior, resize == true ? .tiling : .floating, id.rawValue)
            }
        }
    }

    func testDialogDefaultAndTitleOverride() {
        var panel = standard
        panel["AXSubrole"] = .string(kAXDialogSubrole)
        panel["AXTitle"] = .string("Search")
        panel["AXCloseButton"] = .dict([:])
        let facts = panel.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: true)
        let result = parseConfig("""
        config-version = 2
        [[window-rules]]
        app-id = 'com.example.Editor'
        kind = 'dialog'
        title-regex = '^search$'
        behavior = 'tiling'
        run = ['volume up']
        """)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertNotNil(result.config.windowRules.first?.actions)
        XCTAssertEqual(facts.resolve(appID: app, rules: [], detection: true).behavior, .floating)
        XCTAssertEqual(facts.resolve(appID: app, rules: result.config.windowRules, detection: true).behavior, .tiling)
    }

    func testBrowserPictureInPictureDoesNotPromoteOtherPopups() {
        var pip = standard
        pip["AXTitle"] = .string("Picture-in-Picture")
        for id in [KnownBundleId.zenBrowser, .mozillaFirefox, .chrome, .braveBrowser] {
            let facts = pip.assessWindow(axApp: [:], bundleID: id.rawValue, policy: .regular, level: .alwaysOnTopWindow, resizable: true)
            XCTAssertEqual(facts.kind, .pictureInPicture)
            XCTAssertEqual(facts.automatic, WindowDecision(.floating, .picture))
            XCTAssertEqual(standard.assessWindow(axApp: [:], bundleID: id.rawValue, policy: .regular, level: .alwaysOnTopWindow, resizable: true).automatic,
                           WindowDecision(.ignore, .level))
        }
        XCTAssertEqual(pip.assessWindow(axApp: [:], bundleID: app, policy: .regular, level: .normalWindow, resizable: true).kind, .standard)
    }

    func testInspectorEditsPreserveLegacyRulesAndPutSpecificBeforeGeneral() {
        let original = "config-version = 2\n# keep\n[[on-window-detected]]\nif.app-id = 'com.example.Other'\nrun = 'layout floating'\n"
        let fallback = WindowRule(appID: app, kind: .all, behavior: .ignore)
        let specific = WindowRule(appID: app, kind: .standard, behavior: .tiling)
        let first = SettingsDocument(original).savingPlacement(nil, appID: app, kind: .all, behavior: .ignore)
        let second = SettingsDocument(first).savingPlacement(nil, appID: app, kind: .standard, behavior: .tiling)
        XCTAssertTrue(second.hasPrefix(original))
        let result = parseConfig(second)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(result.config.windowRules, [specific, fallback])
        XCTAssertEqual(result.config.onWindowDetected.count, 1)
        let changed = WindowRule(appID: app, kind: .standard, behavior: .floating)
        let updated = SettingsDocument(second).savingPlacement("window-rules#1", appID: app, kind: .standard, behavior: .floating)
        XCTAssertEqual(parseConfig(updated).config.windowRules, [changed, fallback])
    }

    func testStandaloneLegacyLayoutIsEditableWithoutFlatteningChains() {
        let callback = "[[on-window-detected]]\ncheck-further-callbacks = false\nif.app-id = 'com.example.Editor'\nrun = 'layout floating'\n"
        let doc = SettingsDocument("config-version = 2\n" + callback)
        XCTAssertEqual(doc.simpleLayoutCallback, "on-window-detected#1")
        XCTAssertEqual(doc.placementApp("on-window-detected#1"), app)
        XCTAssertEqual(doc.placementBehavior("on-window-detected#1"), "floating")
        let updated = doc.savingPlacement(doc.simpleLayoutCallback, appID: app, kind: .all, behavior: .tiling)
        let result = parseConfig(updated)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertTrue(result.config.onWindowDetected.isEmpty)
        XCTAssertEqual(result.config.windowRules, [WindowRule(appID: app, kind: .all, behavior: .tiling)])
        XCTAssertNil(SettingsDocument(doc.source + callback).simpleLayoutCallback)
        XCTAssertNil(SettingsDocument(doc.source + "if.workspace = '1'").simpleLayoutCallback)
    }

    func testOrderedRulesWithActionsAndTitleExceptions() {
        let first = SettingsDocument("config-version = 2\n").savingPlacement(nil, appID: "*", kind: .all, behavior: .automatic)
        let second = SettingsDocument(first).savingPlacement(nil, appID: app, kind: .standard, behavior: .automatic,
                                                             pattern: "^Search$", commands: ["move-node-to-workspace 2", "volume up"])
        let result = parseConfig(second)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(result.config.windowRules.first?.matches(appID: app, kind: .standard, title: "search"), true)
        XCTAssertEqual(result.config.windowRules.first?.matches(appID: app, kind: .standard, title: "Other"), false)
        let moved = SettingsDocument(second).movingPlacement("window-rules#1", to: "window-rules#2")
        XCTAssertFalse(parseConfig(moved).allowReloadConfig)
        XCTAssertEqual(SettingsDocument(moved).movingPlacement("window-rules#2", to: "window-rules#1"), second)
        let ignored = SettingsDocument(second).savingPlacement("window-rules#1", appID: app, kind: .standard, behavior: .ignore)
        XCTAssertNil(parseConfig(ignored).config.windowRules.first?.actions)
        XCTAssertNil(parseConfig(ignored).config.windowRules.first?.titlePattern)
    }

    func testInvalidOrShadowedRulesBlockReload() {
        let prefix = "config-version = 2\n[[window-rules]]\n"
        for row in ["app-id = 'test'\nbehavior = 'ignore'\nrun = 'volume up'", "app-id = 'test'\nbehavior = 'floating'\ntitle-regex = '['",
                    "behavior = 'ignore'",  "app-id = 'test'", "app-id = 'test'\nbehavior = 'invalid'",
                    "app-id = 'test'\nkind = 'other'\nbehavior = 'tiling'",
                    "app-id = 'test'\nbehavior = 'tiling'\n[[window-rules]]\napp-id = 'test'\nkind = 'dialog'\nbehavior = 'ignore'"] {
            XCTAssertFalse(parseConfig(prefix + row).allowReloadConfig, row)
        }
    }
}
