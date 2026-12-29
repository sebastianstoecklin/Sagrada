@testable import AppBundle
import Common
import XCTest

final class AppIdentityTest: XCTestCase {
    func testForkHasItsOwnBundleIdentity() {
        assertEquals(stableAeroSpaceAppId, "com.sebastianstoecklin.sagrada")
        #if DEBUG
            assertEquals(aeroSpaceAppId, stableAeroSpaceAppId + ".debug")
            assertEquals(aeroSpaceAppName, "SagradaDebug")
        #else
            assertEquals(aeroSpaceAppId, stableAeroSpaceAppId)
            assertEquals(aeroSpaceAppName, "Sagrada")
        #endif
    }

    func testClientSocketUsesPrivateDirectoryAndForkIdentity() throws {
        let socket = URL(fileURLWithPath: try localSocketPath())
        XCTAssertEqual(socket.lastPathComponent, aeroSpaceAppId + ".sock")
        XCTAssertEqual(try localSocketPath(release: true), socket.deletingLastPathComponent().appendingPathComponent(stableAeroSpaceAppId + ".sock").path)
        let attrs = try FileManager.default.attributesOfItem(atPath: socket.deletingLastPathComponent().path)
        XCTAssertEqual(attrs[.ownerAccountID] as? UInt32, geteuid())
        XCTAssertEqual(try XCTUnwrap(attrs[.posixPermissions] as? Int) & 0o077, 0)
        XCTAssertLessThan(socket.path.utf8.count, MemoryLayout.size(ofValue: sockaddr_un().sun_path))
    }

    func testSocketCleanupPreservesNonSocketPaths() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("placeholder")
        try clearPreviousSocket(at: file.path)
        try Data("keep".utf8).write(to: file)
        XCTAssertThrowsError(try clearPreviousSocket(at: file.path))
        XCTAssertThrowsError(try clearPreviousSocket(at: dir.path))
        XCTAssertEqual(try Data(contentsOf: file), Data("keep".utf8))
    }

    func testConfigUsesSagradaNameAndPreservesUpstreamEnvironment() {
        assertEquals(configDotfileName, ".sagrada.toml")
        assertEquals(AEROSPACE_WINDOW_ID, "AEROSPACE_WINDOW_ID")
        assertEquals(AEROSPACE_WORKSPACE, "AEROSPACE_WORKSPACE")
        assertEquals(AEROSPACE_FOCUSED_WORKSPACE, "AEROSPACE_FOCUSED_WORKSPACE")
        assertEquals(AEROSPACE_PREV_WORKSPACE, "AEROSPACE_PREV_WORKSPACE")
    }
}
