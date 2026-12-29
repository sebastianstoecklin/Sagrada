@testable import AppBundle
import AppKit
import SwiftUI
import XCTest

@MainActor final class HUDAndSwipeTest: XCTestCase {
    func testThreeFingerSwipeCommitsOnceOnLift() {
        var gesture = ThreeFingerSwipe()
        XCTAssertNil(gesture.push(count: 2, x: 0, y: 0, time: 0))
        XCTAssertNil(gesture.push(count: 3, x: 0.62, y: 0.5, time: 0.02))
        XCTAssertNil(gesture.push(count: 3, x: 0.40, y: 0.53, time: 0.1))
        let delta = gesture.push(count: 2, x: 0, y: 0, time: 0.15)
        XCTAssertEqual(delta ?? 0, -0.22, accuracy: 0.001)
        XCTAssertNil(gesture.push(count: 1, x: 0, y: 0, time: 0.18))
        XCTAssertNil(gesture.push(count: 0, x: 0, y: 0, time: 0.2))
        XCTAssertNil(gesture.push(count: 3, x: 0.3, y: 0.45, time: 0.3))
        XCTAssertNil(gesture.push(count: 3, x: 0.7, y: 0.45, time: 0.4))
        XCTAssertGreaterThan(gesture.push(count: 0, x: 0, y: 0, time: 0.45) ?? 0, 0)
    }

    func testRejectsExtraFingersVerticalAndAccidentalTouches() {
        for (fingers, x, y) in [(4, 0.1, 0.5), (3, 0.45, 0.1), (3, 0.55, 0.48), (3, 0.2, 0.2)] {
            var gesture = ThreeFingerSwipe()
            XCTAssertNil(gesture.push(count: 3, x: 0.5, y: 0.5, time: 0))
            XCTAssertNil(gesture.push(count: fingers, x: x, y: y, time: 0.1))
            XCTAssertNil(gesture.push(count: 3, x: x, y: y, time: 0.2))
            XCTAssertNil(gesture.push(count: 0, x: 0, y: 0, time: 0.22))
        }
        var stale = ThreeFingerSwipe()
        XCTAssertNil(stale.push(count: 3, x: 0.1, y: 0.5, time: 1))
        XCTAssertNil(stale.push(count: 3, x: 0.7, y: 0.5, time: 2))
        XCTAssertNil(stale.push(count: 0, x: 0, y: 0, time: 2.1))
    }

    func testTopPanelsStackOnlyWhenOverlappingOnSameDisplay() {
        let screen = CGRect(x: -1500, y: -400, width: 1400, height: 900)
        let size = CGSize(width: 520, height: 72)
        let top = NSPanelHud.topFrame(size: size, screen: screen, trailing: false, avoiding: [])
        XCTAssertEqual(top.maxY, screen.maxY - 24)
        XCTAssertEqual(top.midX, screen.midX)
        let right = NSPanelHud.topFrame(size: CGSize(width: 62, height: 190), screen: screen, trailing: true, avoiding: [top])
        XCTAssertEqual(right.maxX, screen.maxX - 24)
        XCTAssertEqual(right.maxY, top.maxY)
        let lower = NSPanelHud.topFrame(size: size, screen: screen, trailing: false, avoiding: [right, top])
        XCTAssertEqual(lower.maxY, top.minY - 12)
        let third = NSPanelHud.topFrame(size: size, screen: screen, trailing: false, avoiding: [lower, top, right])
        XCTAssertEqual(third.maxY, lower.minY - 12)
        XCTAssertTrue(WorkspacePreferences(defaults: UserDefaults(suiteName: UUID().uuidString)!).hudTop)
        XCTAssertEqual(defaultConfig.desktop.hudTop, true)
    }

    func testPassiveHUDLayout() {
        _ = NSApplication.shared
        let muted = NSHostingView(rootView: VolumeView(volume: 0)).fittingSize
        XCTAssertEqual(muted, NSHostingView(rootView: VolumeView(volume: 1)).fittingSize)
        XCTAssertGreaterThan(muted.height, 150)
        XCTAssertLessThan(muted.width, 90)
        let small = NSHostingView(rootView: SecureInputView(isMinimized: true, toggle: {})).fittingSize
        let large = NSHostingView(rootView: SecureInputView(isMinimized: false, toggle: {})).fittingSize
        XCTAssertGreaterThan(large.width, small.width)
        XCTAssertLessThan(large.width, 440)
        let panel = NSPanelHud()
        XCTAssertFalse(panel.isOpaque)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.styleMask.contains(.hudWindow))
    }

    func testWorkspaceIconsBalanceAcrossTwoRowsWithoutDroppingWindows() {
        for (count, expected) in [(0, []), (1, [1]), (3, [3]), (4, [2, 2]), (5, [3, 2]), (8, [4, 4]), (17, [9, 8])] {
            let rows = WorkspaceHUD.Grid.iconRows(count: count, availableWidth: .infinity)
            XCTAssertEqual(rows.map(\.count), expected)
            XCTAssertEqual(Array(rows.joined()), Array(0..<count))
        }
        let narrow = WorkspaceHUD.Grid.iconRows(count: 12, availableWidth: 110)
        XCTAssertEqual(narrow.map(\.count), [4, 4, 4])
    }

    func testDictationKeepsControlsStable() {
        _ = NSApplication.shared
        func size(_ text: String, paused: Bool, microphone: String = "USB Microphone", continuous: Bool = true) -> CGSize {
            let state = DictationHUD.Content.recording(time: "00:34:12", language: "de-DE", app: "Rex", microphone: microphone, preview: text,
                                                      level: 4, paused: paused, skipped: false, continuous: continuous)
            return NSHostingView(rootView: DictationHUD(content: state, availableWidth: 720, action: {})).fittingSize
        }
        let base = size("", paused: false)
        XCTAssertEqual(base.width, 560)
        XCTAssertGreaterThan(base.height, 40)
        XCTAssertEqual(base, size(String(repeating: "More text ", count: 40), paused: false))
        XCTAssertEqual(base, size("", paused: true))
        let longName = String(repeating: "External USB audio device ", count: 12)
        XCTAssertEqual(base, size("", paused: false, microphone: longName))
        XCTAssertEqual(size("", paused: false, microphone: longName, continuous: false).width, 460)
        let notice = DictationHUD.Content.notice("Transcribing…", recoverable: false)
        XCTAssertFalse(notice.interactive)
        let view = NSHostingView(rootView: DictationHUD(content: notice, availableWidth: 720, action: {}))
        XCTAssertGreaterThan(view.fittingSize.width, 90)
        XCTAssertLessThan(view.fittingSize.width, 500)
    }
}
