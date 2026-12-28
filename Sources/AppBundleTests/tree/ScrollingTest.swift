@testable import AppBundle
import Common
import XCTest

@MainActor
final class ScrollingTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
    }

    func testViewportFollowsFocusAndClampsAfterClose() {
        func strip(_ count: Int, _ focus: Int, _ previous: CGFloat) -> ScrollingStrip {
            ScrollingStrip(width: 1010, height: 800, gap: 10, widths: Array(repeating: nil, count: count), focus: focus, previous: previous)
        }
        let right = strip(4, 3, 0)
        XCTAssertEqual(right.columns.map(\.minX), [-912, -438, 36, 510])
        XCTAssertEqual(right.columns.map(\.width), [464, 464, 464, 464])
        XCTAssertEqual(strip(4, 2, right.offset).offset, right.offset)
        let middle = strip(4, 1, right.offset)
        XCTAssertEqual(middle.offset, 474)
        XCTAssertEqual(middle.columns[0].maxX, 26)
        XCTAssertEqual(middle.columns[3].minX, 984)
        let single = strip(1, 0, right.offset)
        XCTAssertEqual(single.columns[0], CGRect(x: 36, y: 0, width: 938, height: 800))
        XCTAssertEqual(single.offset, 0)
        XCTAssertEqual(strip(2, 1, right.offset).offset, 0)
        XCTAssertEqual(strip(0, 0, right.offset).offset, 0)
    }

    func testSingleTileExpandsAgainAfterClosingSecondWindow() async throws {
        let workspace = Workspace.get(byName: name)
        workspace.tilingStyle = .scrolling
        let first = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        let original = try XCTUnwrap(first.lastAppliedLayoutPhysicalRect).axFrame
        let bounds = workspace.workspaceMonitor.visibleRectPaddedByOuterGaps.axFrame
        XCTAssertGreaterThan(original.width, bounds.width * 0.8)
        XCTAssertEqual(original.midX, bounds.midX, accuracy: 0.01)
        let second = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        let half = try XCTUnwrap(first.lastAppliedLayoutPhysicalRect).axFrame
        XCTAssertEqual(half.minX, original.minX)
        XCTAssertLessThanOrEqual(half.width, original.width / 2)
        second.closeAxWindow()
        try await workspace.layoutWorkspace()
        XCTAssertEqual(first.lastAppliedLayoutPhysicalRect?.axFrame, original)
        XCTAssertNil(first.scrollingWidth)
    }

    func testPreviewOnlyAtFreeEdges() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let adjacent = screen.offsetBy(dx: 1000, dy: 0)
        let preview = CGRect(x: 970, y: 10, width: 460, height: 780)
        XCTAssertTrue(ScrollingStrip.canShow(preview, on: screen, among: [screen]))
        XCTAssertFalse(ScrollingStrip.canShow(preview, on: screen, among: [screen, adjacent]))
        XCTAssertFalse(ScrollingStrip.canShow(preview.offsetBy(dx: 470, dy: 0), on: screen, among: [screen]))
    }

    func testWideColumnFitsDisplay() {
        let strip = ScrollingStrip(width: 900, height: 600, gap: 10, widths: [300, 1200], focus: 1, previous: 0)
        XCTAssertEqual(strip.columns[1], CGRect(x: 0, y: 0, width: 900, height: 600))
    }

    func testTogglePreservesSplitsAndNavigatesAcrossVerticalSiblings() async throws {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let nested = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let second = TestWindow.new(id: 2, parent: nested)
        let third = TestWindow.new(id: 3, parent: nested)
        XCTAssertTrue(second.focusWindow())
        let tree = root.layoutDescription
        let toggle = parseCommand("layout --root dwindle scrolling").cmdOrDie
        await toggle.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(workspace.tilingStyle, .scrolling)
        XCTAssertEqual(Workspace.get(byName: "other").tilingStyle, .dwindle)
        try await workspace.layoutWorkspace()
        let preview = try XCTUnwrap(third.lastAppliedLayoutVirtualRect)
        XCTAssertGreaterThan(preview.maxX, workspace.workspaceMonitor.rect.maxX)
        XCTAssertLessThan(preview.minX, workspace.workspaceMonitor.rect.maxX)
        await parseCommand("focus right").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(focus.windowOrNil, third)
        try await workspace.layoutWorkspace()
        let visible = try XCTUnwrap(third.lastAppliedLayoutPhysicalRect)
        XCTAssertLessThan(visible.maxX, workspace.workspaceMonitor.rect.maxX)
        XCTAssertEqual(visible.width, preview.width)
        await parseCommand("resize smart -50").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertNotNil(third.scrollingWidth)
        await toggle.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(workspace.tilingStyle, .dwindle)
        assertEquals(root.layoutDescription, tree)
    }

    func testStyleIsIndependentOfFloatingAndRejectsMixedTargets() async {
        let workspace = Workspace.get(byName: "other")
        workspace.windowMode = .floating
        await parseCommand("layout --workspace other --root scrolling").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(workspace.windowMode, .floating)
        XCTAssertEqual(workspace.tilingStyle, .scrolling)
        XCTAssertNil(parseCommand("layout scrolling").cmdOrNil)
        XCTAssertNil(parseCommand("layout --root scrolling tiles").cmdOrNil)
        XCTAssertNil(parseCommand("layout --root dwindle floating").cmdOrNil)
    }
}
