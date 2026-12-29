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
        XCTAssertEqual(facts.automatic, WindowDecision(.floating, .photoBooth))
        let rules = [WindowRule(appID: id, kind: .dialog, behavior: .floating), WindowRule(appID: id, kind: .all, behavior: .ignore)]
        XCTAssertEqual(facts.resolve(appID: id, rules: rules, detection: true), WindowDecision(.ignore, .personal, ruleNumber: 2))
        XCTAssertEqual(facts.resolve(appID: id, rules: [], detection: false), WindowDecision(.tiling, .disabled))
        XCTAssertEqual(facts.resolve(appID: id, rules: rules, detection: false).behavior, .ignore)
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
        let first = SettingsDocument(original).addingPlacement(fallback)
        let second = SettingsDocument(first).addingPlacement(specific)
        XCTAssertTrue(second.hasPrefix(original))
        let result = parseConfig(second)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(result.config.windowRules, [specific, fallback])
        XCTAssertEqual(result.config.onWindowDetected.count, 1)
        let changed = WindowRule(appID: app, kind: .standard, behavior: .floating)
        let updated = SettingsDocument(second).addingPlacement(changed)
        XCTAssertEqual(parseConfig(updated).config.windowRules, [changed, fallback])
    }

    func testInvalidOrShadowedRulesBlockReload() {
        let prefix = "config-version = 2\n[[window-rules]]\n"
        for row in ["behavior = 'ignore'", "app-id = 'test'", "app-id = 'test'\nbehavior = 'invalid'",
                    "app-id = 'test'\nkind = 'other'\nbehavior = 'tiling'",
                    "app-id = 'test'\nbehavior = 'tiling'\n[[window-rules]]\napp-id = 'test'\nkind = 'dialog'\nbehavior = 'ignore'"] {
            XCTAssertFalse(parseConfig(prefix + row).allowReloadConfig, row)
        }
    }
}
