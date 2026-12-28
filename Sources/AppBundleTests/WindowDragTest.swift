@testable import AppBundle
import AppKit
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
        let view = WorkspaceHUD(items: items, selected: source.name, floating: false, count: 17, dragging: true, maxWidth: 420)
        let size = NSHostingView(rootView: view).fittingSize
        XCTAssertEqual(size.width, view.grid.size.width + 16, accuracy: 1)
        XCTAssertEqual(size.height, view.grid.size.height + 16, accuracy: 1)
        XCTAssertLessThanOrEqual(size.width, 420)
        XCTAssertGreaterThan(view.grid.frames[0].height, view.grid.frames[1].height)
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
