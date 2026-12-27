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
        XCTAssertEqual(right.columns.map(\.minX), [-1020, -510, 0, 510])
        XCTAssertEqual(right.columns.map(\.width), [500, 500, 500, 500])
        XCTAssertEqual(strip(4, 2, right.offset).offset, right.offset)
        XCTAssertEqual(strip(4, 1, right.offset).offset, 510)
        XCTAssertEqual(strip(2, 1, right.offset).offset, 0)
        XCTAssertEqual(strip(0, 0, right.offset).offset, 0)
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
        XCTAssertNil(third.lastAppliedLayoutPhysicalRect)
        await parseCommand("focus right").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(focus.windowOrNil, third)
        try await workspace.layoutWorkspace()
        XCTAssertNotNil(third.lastAppliedLayoutPhysicalRect)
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
