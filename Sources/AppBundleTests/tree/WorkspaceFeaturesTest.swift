@testable import AppBundle
import Common
import XCTest

@MainActor
final class WorkspaceFeaturesTest: XCTestCase {
    private var screen: CGRect { CGRect(x: 0, y: 0, width: 1440, height: 900) }
    private var frame: CGRect { CGRect(x: 120, y: 80, width: 800, height: 550) }
    private func identity(_ id: UInt32 = 8, launch: Double = 123) -> WindowIdentity {
        WindowIdentity(bundle: "example.app", pid: 7, launch: Date(timeIntervalSinceReferenceDate: launch), id: id)
    }
    private func record(_ id: UInt32 = 8, title: String = "Secret document", frame: CGRect? = nil) -> WindowRecord {
        WindowRecord(identity: identity(id), slot: UUID(), titleDigest: WindowRecord.digest(title), workspace: "3", floating: true, frame: frame ?? self.frame)
    }

    func testLoadingPreferencesNeverCallsSettersDuringInitialization() throws {
        final class ReadOnlyDefaults: UserDefaults {
            override func set(_ value: Any?, forKey key: String) {
                XCTFail("Initialization invoked a preference setter: \(key)")
            }
        }
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let defaults = try XCTUnwrap(ReadOnlyDefaults(suiteName: suite))
        XCTAssertNil(WorkspacePreferences(defaults: defaults).border)
        store.set(true, forKey: "nativeFocusBorder")
        store.set(4, forKey: "nativeFocusWidth")
        store.set("0xff44daba", forKey: "nativeFocusColor")
        let preferences = WorkspacePreferences(defaults: defaults)
        XCTAssertEqual(preferences.border, true)
        XCTAssertEqual(preferences.width, 4)
        XCTAssertEqual(preferences.color, "0xff44daba")
    }

    func testCrashRecoveryPreservesFirstFrameUntilConfirmed() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = WindowJournal(directory: dir)
        XCTAssertTrue(journal.recordBeforeParking(record()))
        XCTAssertTrue(journal.recordBeforeParking(record(frame: CGRect(x: 1439, y: 899, width: 800, height: 500))))
        let restored = WindowJournal(directory: dir)
        XCTAssertEqual(restored.recovery(identity())?.frame, frame)
        XCTAssertNil(restored.recovery(identity())?.titleDigest)
        XCTAssertNil(restored.recovery(identity(launch: 124)))
        restored.confirmed([identity(launch: 124)])
        XCTAssertNotNil(restored.recovery(identity()))
        restored.confirmed([identity()])
        XCTAssertNil(WindowJournal(directory: dir).recovery(identity()))
    }

    func testCorruptJournalDoesNotAllowUnrecoverableParking() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        let file = dir.appending(path: "parked-windows.json")
        let corrupt = Data("incomplete".utf8)
        try corrupt.write(to: file)
        let journal = WindowJournal(directory: dir)
        XCTAssertFalse(journal.recordBeforeParking(record()))
        XCTAssertNotNil(journal.error)
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    func testMemoryFileIsPrivateAndIndependentOfRecovery() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let journal = WindowJournal(directory: dir)
        let entry = record()
        XCTAssertTrue(journal.recordBeforeParking(entry))
        journal.storeMemory([entry])
        let file = dir.appending(path: "window-memory.json")
        let bytes = try Data(contentsOf: file)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("Secret document"))
        XCTAssertEqual(try JSONDecoder().decode(LayoutMemory.self, from: bytes).windows, [entry])
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
        journal.forget()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNotNil(WindowJournal(directory: dir).recovery(identity()))
    }

    func testLayoutRestoresSplitsOnlyWhenEveryLogicalSlotMatches() async throws {
        setUpWorkspacesForTests()
        let workspace = focus.workspace
        let root = workspace.rootTilingContainer
        root.changeOrientation(.h)
        let first = TestWindow.new(id: 1, parent: root)
        let nested = TilingContainer(parent: root, adaptiveWeight: 3, .v, .accordion, index: INDEX_BIND_LAST)
        let second = TestWindow.new(id: 2, parent: nested)
        let third = TestWindow.new(id: 3, parent: nested)
        let saved = try JSONDecoder().decode(FrozenContainer.self, from: JSONEncoder().encode(FrozenContainer(root)))
        first.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        second.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        third.bindAsFloatingWindow(to: workspace)
        let partial = FrozenContainer(root)
        XCTAssertFalse(saved.restore(on: workspace))
        XCTAssertEqual(FrozenContainer(root), partial)
        third.bind(to: root, adaptiveWeight: 1, index: 0)
        XCTAssertTrue(saved.restore(on: workspace))
        XCTAssertEqual(FrozenContainer(root), saved)
    }

    func testReopenedWindowNeedsUnambiguousMatch() {
        let entry = record()
        XCTAssertEqual(WindowRecord.match(identity(), digest: nil, in: [entry]), entry)
        let reopened = identity(80, launch: 124)
        XCTAssertEqual(WindowRecord.match(reopened, digest: entry.titleDigest, in: [entry]), entry)
        XCTAssertNil(WindowRecord.match(reopened, digest: entry.titleDigest, in: [entry, record(9)]))
        XCTAssertNil(WindowRecord.match(identity(80), digest: entry.titleDigest, in: [entry]))
        XCTAssertNil(WindowRecord.match(reopened, digest: nil, in: [entry]))
        XCTAssertNil(WindowRecord.digest(""))
    }

    func testMemoryRetainsRecentlyClosedAppsWithoutDuplicatingSlots() {
        let entries = (1...140).map { record(UInt32($0)) }
        let updated = WindowRecord.merging(live: [entries[0]], previous: entries)
        XCTAssertEqual(updated.count, 129)
        XCTAssertEqual(updated.filter { $0.slot == entries[0].slot }.count, 1)
    }

    func testDisconnectedScreenAndCornerSliver() {
        let parked = CGRect(x: 1439, y: 899, width: 1600, height: 500)
        XCTAssertFalse(parked.isOnScreen([screen]))
        XCTAssertEqual(parked.fitted(to: screen), CGRect(x: 0, y: 400, width: 1440, height: 500))
        XCTAssertTrue(parked.fitted(to: screen).isOnScreen([screen]))
        let left = screen.offsetBy(dx: -1440, dy: -300)
        XCTAssertEqual(frame.fitted(to: left).maxX, 0)
        XCTAssertTrue(frame.fitted(to: left).isOnScreen([screen, left]))
    }

    func testNativeTabReplacementRejectsAmbiguousChanges() {
        XCTAssertEqual(LogicalSlot.replacement(known: [2, 4], listed: [2, 5], focused: 5), 4)
        XCTAssertNil(LogicalSlot.replacement(known: [2, 4], listed: [5], focused: 5))
        XCTAssertNil(LogicalSlot.replacement(known: [2, 4], listed: [2, 5, 6], focused: 5))
        XCTAssertNil(LogicalSlot.replacement(known: [2, 4], listed: [2, 5], focused: 2))
        XCTAssertTrue(LogicalSlot.sameFrame(frame, frame.offsetBy(dx: 2, dy: -1)))
        XCTAssertFalse(LogicalSlot.sameFrame(frame, frame.offsetBy(dx: 10, dy: 0)))
    }

    func testSwipeEdgesDirectionAndVerticalRejection() {
        let choices = ["1", "3", "6"]
        func next(_ from: String, _ dx: CGFloat, _ dy: CGFloat = 0, reversed: Bool = false) -> String? {
            WorkspaceSwipe.destination(choices, from: from, deltaX: dx, deltaY: dy, reverse: reversed)
        }
        XCTAssertEqual(next("1", -1), "3")
        XCTAssertEqual(next("3", -1, reversed: true), "1")
        XCTAssertNil(next("6", -1))
        XCTAssertNil(next("1", 1))
        XCTAssertNil(next("3", 1, 2))
    }

    func testContinuousGestureFiresOnlyOnce() {
        var input = SwipeAccumulator()
        XCTAssertNil(input.push(dx: 40, dy: 0, began: true))
        XCTAssertEqual(input.push(dx: 60, dy: 0, began: false), 100)
        XCTAssertNil(input.push(dx: 120, dy: 0, began: false))
        XCTAssertNil(input.push(dx: 2, dy: 140, began: true))
        XCTAssertEqual(input.push(dx: -105, dy: 1, began: true), -105)
    }

    func testFocusBorderFollowsIndividualCorners() {
        let size = CGSize(width: 240, height: 160)
        let path = FocusRingCorners(16, 0, 16, 0).path(size: size, width: 3)
        func painted(_ x: CGFloat, _ y: CGFloat) -> Bool {
            path.contains(CGPoint(x: x, y: y), using: .evenOdd)
        }
        XCTAssertFalse(painted(1, 1))
        XCTAssertTrue(painted(239, 1))
        XCTAssertFalse(painted(239, 159))
        XCTAssertTrue(painted(1, 159))
        XCTAssertTrue(painted(120, 2.9))
        XCTAssertFalse(painted(120, 3.1))
        XCTAssertFalse(painted(120, 80))
    }

    func testFocusBorderKeepsItsInsideEdgeAtDifferentWidths() {
        let corners = FocusRingCorners(16, 16, 16, 16)
        for width: CGFloat in [1, 2, 8, 24] {
            let size = CGSize(width: 300 + 2 * width, height: 200 + 2 * width)
            let path = corners.path(size: size, width: width)
            XCTAssertEqual(path.boundingBoxOfPath, CGRect(origin: .zero, size: size))
            XCTAssertTrue(path.contains(CGPoint(x: width - 0.5, y: 100), using: .evenOdd))
            XCTAssertFalse(path.contains(CGPoint(x: width + 0.5, y: 100), using: .evenOdd))
        }
    }

    func testFirstFloatAndSavedSizes() {
        XCTAssertEqual(initialFloatingFrame(saved: nil, tiled: nil, bounds: screen), CGRect(x: 144, y: 90, width: 1152, height: 720))
        XCTAssertEqual(initialFloatingFrame(saved: screen.size, tiled: screen, bounds: screen).width, 1152)
        XCTAssertEqual(initialFloatingFrame(saved: frame.size, tiled: screen, bounds: screen).size, frame.size)
        let secondary = screen.offsetBy(dx: -1440, dy: 80)
        XCTAssertTrue(secondary.contains(initialFloatingFrame(saved: frame.size, tiled: screen, bounds: secondary)))
    }

    func testOverlayCoordinatesAndFilters() {
        XCTAssertEqual(WorkspaceOverlays.appKitFrame(frame, primaryHeight: 900), CGRect(x: 120, y: 270, width: 800, height: 550))
        var settings = BordersConfig()
        settings.whitelist = "Finder, Safari"
        XCTAssertTrue(WorkspaceOverlays.allowed("finder", by: settings))
        XCTAssertFalse(WorkspaceOverlays.allowed("Preview", by: settings))
        settings.blacklist = "Safari"
        XCTAssertFalse(WorkspaceOverlays.allowed("Safari", by: settings))
    }
}
