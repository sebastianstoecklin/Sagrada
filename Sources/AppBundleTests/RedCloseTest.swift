@testable import AppBundle
import AppKit
import XCTest

@MainActor final class RedCloseTest: XCTestCase {
    private func hit(_ windows: Set<CGWindowID>) -> RedClose.Hit {
        .init(pid: 123, window: 10, button: CGRect(x: 1, y: 1, width: 14, height: 14), windows: windows)
    }

    func testDefaultsAndOptOut() {
        let defaults = parseConfig("config-version = 2").config.desktop
        XCTAssertTrue(defaults.quitOnRedClose)
        XCTAssertTrue(defaults.onlyLastWindow)
        let disabled = parseConfig("config-version = 2\n[desktop]\nquit-on-red-close = false")
        XCTAssertTrue(disabled.errors.isEmpty)
        XCTAssertFalse(disabled.config.desktop.quitOnRedClose)
        let all = parseConfig("config-version = 2\n[desktop]\nquit-only-last-window = false")
        XCTAssertTrue(all.errors.isEmpty)
        XCTAssertFalse(all.config.desktop.onlyLastWindow)
        XCTAssertFalse(parseConfig("config-version = 2\n[desktop]\nquit-on-red-close = 'yes'").errors.isEmpty)
    }

    func testOnlyQuitAfterSuccessfulClose() {
        XCTAssertTrue(RedClose.shouldQuit(hit([10]), remaining: [], onlyLast: true))
        XCTAssertFalse(RedClose.shouldQuit(hit([10]), remaining: [10], onlyLast: true))
        XCTAssertFalse(RedClose.shouldQuit(hit([10]), remaining: [10, 11], onlyLast: false))
        XCTAssertFalse(RedClose.shouldQuit(hit([10]), remaining: [11], onlyLast: false))
        XCTAssertFalse(RedClose.shouldQuit(hit([]), remaining: [], onlyLast: false))
    }

    func testOtherWindowsAreProtectedByDefault() {
        XCTAssertFalse(RedClose.shouldQuit(hit([10, 11]), remaining: [11], onlyLast: true))
        XCTAssertTrue(RedClose.shouldQuit(hit([10, 11]), remaining: [11], onlyLast: false))
        XCTAssertFalse(RedClose.shouldQuit(hit([10, 11]), remaining: [10], onlyLast: false))
        XCTAssertFalse(RedClose.shouldQuit(hit([10, 11]), remaining: [], onlyLast: false))
    }

    func testSettingsTranslations() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("resources")
        func translations(_ code: String) throws -> [String: String] {
            let data = try Data(contentsOf: resources.appendingPathComponent("\(code).lproj/Localizable.strings"))
            let plist = try unsafe PropertyListSerialization.propertyList(from: data, format: nil)
            return try XCTUnwrap(plist as? [String: String])
        }
        let keys = Set(try translations("de").keys)
        for code in ["es", "fr"] {
            let strings = try translations(code)
            XCTAssertEqual(Set(strings.keys), keys)
            XCTAssertFalse(strings.values.contains(""))
            XCTAssertNotNil(strings["Quit apps with the red close button"])
        }
    }
}
