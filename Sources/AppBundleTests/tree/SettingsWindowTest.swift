@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor final class SettingsWindowTest: XCTestCase {
    override func setUp() async throws {
        _ = NSApplication.shared
        setUpWorkspacesForTests()
    }

    private func makePanel() -> NSWindow {
        let panel = NSWindow(contentRect: CGRect(x: 60, y: 80, width: 940, height: 660),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.title = "Sagrada"
        return panel
    }

    func testSettingsIsOneNativeTileAndDetachesWithoutClosingOtherWindows() async throws {
        let source = Workspace.get(byName: name)
        let first = TestWindow.new(id: 72001, parent: source.rootTilingContainer)
        XCTAssertTrue(first.focusWindow())
        let panel = makePanel()
        let settings = try XCTUnwrap(SettingsWindow.attach(panel, to: source))
        defer { settings.detach(); panel.close() }
        XCTAssertTrue(SettingsWindow.attach(panel, to: source) === settings)
        XCTAssertTrue(Window.get(byId: settings.windowId) === settings)
        XCTAssertEqual(source.rootTilingContainer.allLeafWindowsRecursive.count, 2)
        XCTAssertTrue(settings.focusWindow())
        XCTAssertTrue(focus.windowOrNil === settings)
        let title = try await settings.getTitle(.nonCancellable)
        XCTAssertEqual(title, "Sagrada")
        try await source.layoutWorkspace()
        let rect = try await settings.getAxRect(.nonCancellable)
        XCTAssertEqual(rect?.axFrame, settings.lastAppliedLayoutPhysicalRect?.axFrame)
        XCTAssertLessThanOrEqual(try XCTUnwrap(first.lastAppliedLayoutPhysicalRect).maxX, try XCTUnwrap(rect).minX)
        settings.detach()
        XCTAssertNil(Window.get(byId: settings.windowId))
        XCTAssertTrue(focus.windowOrNil === first)
        XCTAssertEqual(source.rootTilingContainer.allLeafWindowsRecursive, [first])
    }

    func testClosingSettingsReleasesOnlyTheTileAndAllowsReopening() async throws {
        let preferences = WorkspacePreferences()
        let workspace = Workspace.get(byName: name)
        for shortcut: (key: String, code: UInt16)? in [nil, ("w", 13), ("q", 12)] {
            let panel = preferences.prepareWindow()
            let node = try XCTUnwrap(SettingsWindow.attach(panel, to: workspace))
            defer { node.detach() }
            XCTAssertTrue(node.focusWindow())
            if let shortcut {
                let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: shortcut.key,
                    charactersIgnoringModifiers: shortcut.key, isARepeat: false, keyCode: shortcut.code))
                XCTAssertTrue(panel.performKeyEquivalent(with: event))
            } else {
                let result = await parseCommand("close --quit-if-last-window").cmdOrDie.run(.defaultEnv, .emptyStdin)
                XCTAssertEqual(result.exitCode.rawValue, 0)
            }
            XCTAssertFalse(preferences.hasOpenWindow)
            XCTAssertNil(SettingsWindow.current)
            XCTAssertTrue(workspace.isEffectivelyEmpty)
        }
    }

    func testSettingsFollowsWorkspaceModeAndCanMoveToScrolling() async throws {
        let source = Workspace.get(byName: name)
        try await source.setWindowMode(.floating)
        let panel = makePanel()
        let settings = try XCTUnwrap(SettingsWindow.attach(panel, to: source))
        defer { settings.detach(); panel.close() }
        XCTAssertTrue(settings.isFloating)
        let target = Workspace.get(byName: "2")
        target.tilingStyle = .scrolling
        _ = moveWindowToWorkspace(settings, target, CmdIoImpl.emptyStdinIgnoringOut, focusFollowsWindow: true, failIfNoop: true)
        XCTAssertFalse(settings.isFloating)
        XCTAssertTrue(settings.nodeWorkspace === target)
        try await target.layoutWorkspace()
        XCTAssertNotNil(settings.lastAppliedLayoutPhysicalRect)
        try await settings.hideInCorner(.bottomRightCorner)
        XCTAssertTrue(settings.isHiddenInCorner)
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(settings.isBound)
    }
}
