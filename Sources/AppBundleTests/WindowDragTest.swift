@testable import AppBundle
import AppKit
import Carbon
import SwiftUI
import XCTest

@MainActor final class WindowDragTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private let frame = CGRect(x: 30, y: 80, width: 540, height: 360)

    func testContentSelectionAndEdgeResizeAreNotMoves() {
        let source = focus.workspace
        let window = TestWindow.new(id: 1, parent: source.rootTilingContainer)
        let drag = WindowDrag(window: window, source: source, start: .zero, frame: frame)
        let pointer = CGPoint(x: 40, y: 30)
        XCTAssertFalse(drag.hasMoved(to: frame, pointer: pointer))
        XCTAssertFalse(drag.hasMoved(to: frame.insetBy(dx: 20, dy: 0), pointer: pointer))
        XCTAssertFalse(drag.hasMoved(to: frame.offsetBy(dx: 1, dy: 0), pointer: pointer))
        XCTAssertFalse(drag.hasMoved(to: frame.offsetBy(dx: 40, dy: -30), pointer: .zero))
        XCTAssertFalse(drag.hasMoved(to: frame.offsetBy(dx: -40, dy: 30), pointer: pointer))
        XCTAssertTrue(drag.hasMoved(to: frame.offsetBy(dx: 40, dy: -30), pointer: pointer))
    }

    func testNumberRowAndKeypadSelectWithoutCreatingWorkspaces() {
        let source = focus.workspace
        let window = TestWindow.new(id: 1, parent: source.rootTilingContainer)
        let drag = WindowDrag(window: window, source: source, start: .zero, frame: frame)
        XCTAssertFalse(drag.selectNumber(keyCode: UInt32(kVK_ANSI_A), flags: []))
        XCTAssertNil(drag.keyboardTarget)
        XCTAssertTrue(drag.selectNumber(keyCode: UInt32(kVK_ANSI_3), flags: []))
        XCTAssertEqual(drag.keyboardTarget, "3")
        XCTAssertTrue(drag.selectNumber(keyCode: UInt32(kVK_ANSI_Keypad9), flags: [.maskShift, .maskNumericPad]))
        for modifier: CGEventFlags in [.maskCommand, .maskAlternate, .maskControl] {
            XCTAssertFalse(drag.selectNumber(keyCode: UInt32(kVK_ANSI_1), flags: modifier))
        }
        XCTAssertEqual(drag.keyboardTarget, "9")
        XCTAssertEqual(Workspace.all.count, 1)
        XCTAssertTrue(window.nodeWorkspace === source)
    }

    func testSecondTileGoesBesideExistingTileEvenWithVerticalRoot() async throws {
        let source = focus.workspace
        let target = Workspace.get(byName: "2")
        let root = target.rootTilingContainer
        root.changeOrientation(.v)
        let first = TestWindow.new(id: 1, parent: root)
        let second = TestWindow.new(id: 2, parent: source.rootTilingContainer)
        try await target.layoutWorkspace()
        let drag = WindowDrag(window: second, source: source, start: .zero, frame: frame)
        drag.drop(on: target, modifiers: [])
        try await target.layoutWorkspace()
        let left = try XCTUnwrap(first.lastAppliedLayoutPhysicalRect).axFrame
        let right = try XCTUnwrap(second.lastAppliedLayoutPhysicalRect).axFrame
        XCTAssertLessThanOrEqual(left.maxX, right.minX)
        XCTAssertEqual(left.minY, right.minY)
        XCTAssertEqual(left.width, right.width, accuracy: 1)
        XCTAssertEqual(left.height, right.height)
    }

    func testIncomingThirdTileRespectsExistingOrientation() {
        let source = focus.workspace
        let target = Workspace.get(byName: "2")
        let root = target.rootTilingContainer
        root.changeOrientation(.v)
        TestWindow.new(id: 1, parent: root)
        TestWindow.new(id: 2, parent: root)
        let third = TestWindow.new(id: 3, parent: source.rootTilingContainer)
        WindowDrag(window: third, source: source, start: .zero, frame: frame).drop(on: target, modifiers: .shift)
        XCTAssertEqual(root.orientation, .v)
        XCTAssertTrue(focus.workspace === source)
    }

    func testDropFollowsAndShiftReturnsToSource() {
        let source = focus.workspace
        let destination = Workspace.get(byName: "2")
        destination.tilingStyle = .scrolling
        let window = TestWindow.new(id: 1, parent: source.rootTilingContainer)
        XCTAssertTrue(window.focusWindow())
        WindowDrag(window: window, source: source, start: .zero, frame: frame).drop(on: destination, modifiers: [])
        XCTAssertTrue(window.nodeWorkspace === destination)
        XCTAssertTrue(focus.workspace === destination)
        XCTAssertTrue(focus.windowOrNil === window)
        let other = TestWindow.new(id: 2, parent: destination.rootTilingContainer)
        WindowDrag(window: window, source: destination, start: .zero, frame: frame).drop(on: source, modifiers: [.shift, .option])
        XCTAssertTrue(window.nodeWorkspace === source)
        XCTAssertTrue(focus.workspace === destination)
        XCTAssertTrue(focus.windowOrNil === other)
    }

    func testShiftDropLastWindowIntoFloatingWorkspace() async throws {
        let source = focus.workspace
        let destination = Workspace.get(byName: "2")
        destination.windowMode = .floating
        let window = TestWindow.new(id: 1, parent: source.rootTilingContainer)
        XCTAssertTrue(window.focusWindow())
        WindowDrag(window: window, source: source, start: .zero, frame: frame).drop(on: destination, modifiers: .shift)
        XCTAssertTrue(window.nodeWorkspace === destination)
        XCTAssertTrue(window.isFloating)
        XCTAssertTrue(focus.workspace === source)
        XCTAssertNil(focus.windowOrNil)
        let rect = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(rect?.axFrame, frame.fitted(to: destination.workspaceMonitor.visibleRect.axFrame))
    }

    func testSameWorkspaceDoesNotReorderAndStaleDropDoesNothing() {
        let source = focus.workspace
        let window = TestWindow.new(id: 1, parent: source.rootTilingContainer)
        TestWindow.new(id: 2, parent: source.rootTilingContainer)
        let drag = WindowDrag(window: window, source: source, start: .zero, frame: frame)
        drag.drop(on: source, modifiers: [])
        XCTAssertEqual(source.rootTilingContainer.allLeafWindowsRecursive.map(\.windowId), [1, 2])
        window.closeAxWindow()
        drag.drop(on: Workspace.get(byName: "2"), modifiers: [])
        XCTAssertNil(window.parent)
    }

    func testOrdinaryDropSwapsOnlyWithTileAtReleasePoint() async throws {
        let source = focus.workspace
        source.tilingStyle = .scrolling
        let root = source.rootTilingContainer
        let first = TestWindow.new(id: 1, parent: root)
        TestWindow.new(id: 2, parent: root)
        let last = TestWindow.new(id: 3, parent: root)
        try await source.layoutWorkspace()
        let point = try XCTUnwrap(last.lastAppliedLayoutPhysicalRect).center
        try await moveWithMouse(first, at: point)
        XCTAssertEqual(root.allLeafWindowsRecursive.map(\.windowId), [3, 2, 1])
    }

    func testFloatingDropRestoresPositionRatherThanLeavingWindowAtBottom() async throws {
        let source = focus.workspace
        let destination = Workspace.get(byName: "2")
        let window = TestWindow.new(id: 1, parent: source.floatingWindowsContainer)
        let drag = WindowDrag(window: window, source: source, start: .zero, frame: frame)
        window.setAxFrame(CGPoint(x: 0, y: 900), frame.size)
        drag.drop(on: destination, modifiers: [])
        let rect = try await window.getAxRect(.nonCancellable)
        XCTAssertEqual(rect?.axFrame, frame.fitted(to: destination.workspaceMonitor.visibleRect.axFrame))
        XCTAssertTrue(window.isFloating)
        XCTAssertTrue(focus.workspace === destination)
    }

    func testAllIconsAndWrappedDropTargetsUseRenderedGeometry() throws {
        _ = NSApplication.shared
        let source = focus.workspace
        for i in UInt32(1)...17 { TestWindow.new(id: i, parent: source.rootTilingContainer) }
        let items = [WorkspaceHUD.Item(source)] + (2...12).map { WorkspaceHUD.Item(id: String($0), occupied: false) }
        XCTAssertEqual(items[0].icons.count, 17)
        let view = WorkspaceHUD(items: items, selected: source.name, arrangement: .dwindle, count: 17, dragging: true, maxWidth: 420)
        let size = NSHostingView(rootView: view).fittingSize
        let passive = WorkspaceHUD(items: items, selected: "3", arrangement: .floating, count: 0, maxWidth: 420)
        XCTAssertEqual(NSHostingView(rootView: passive).fittingSize, size)
        XCTAssertEqual(passive.grid.frames, view.grid.frames)
        XCTAssertEqual(size.width, view.grid.size.width + 16 + WorkspaceHUD.Grid.summaryWidth, accuracy: 1)
        XCTAssertEqual(size.height, view.grid.size.height + 16, accuracy: 1)
        XCTAssertLessThanOrEqual(size.width, 420)
        XCTAssertEqual(view.grid.frames[0].height, view.grid.frames[1].height)
        XCTAssertEqual(view.grid.rows[0].map(\.count), [9, 8])
        XCTAssertGreaterThan(view.grid.frames.last!.minY, 0)
        let panel = CGRect(origin: CGPoint(x: -1240, y: -300), size: size)
        for (i, frame) in view.grid.frames.enumerated() {
            let center = CGPoint(x: panel.minX + 8 + frame.midX, y: panel.maxY - 8 - frame.midY)
            XCTAssertEqual(view.grid.index(at: center, in: panel), i)
            XCTAssertNil(view.grid.index(at: CGPoint(x: center.x + frame.width / 2 + 2, y: center.y), in: panel))
        }
        XCTAssertNil(view.grid.index(at: panel.origin, in: panel))
    }
}
