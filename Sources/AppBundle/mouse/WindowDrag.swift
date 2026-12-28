import AppKit
import Carbon
import Common
import HotKey

/// Mouse coordinates are AppKit screen points; WindowServer frames use AX coordinates.
/// Wait for the actual window to move, not just a mouse drag inside an editor.
@MainActor
final class WindowDrag {
    private static var press: WindowDrag?
    private let window: Window
    private let source: Workspace
    private let start: CGPoint
    private let frame: CGRect
    private var moving = false
    private var lastProbe = -Double.infinity
    private var releaseWatch: Task<Void, Never>?
    private var numberTap: CFMachPort?
    private var numberSource: CFRunLoopSource?
    private(set) var keyboardTarget: String?

    init(window: Window, source: Workspace, start: CGPoint, frame: CGRect) {
        self.window = window
        self.source = source
        self.start = start
        self.frame = frame
    }

    private static func bounds(of id: CGWindowID) -> CGRect? {
        guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [NSDictionary],
              let rect = rows.first?[kCGWindowBounds] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: rect)
    }

    static func mouseDown(_ event: NSEvent) {
        cancel()
        guard TrayMenuModel.shared.isEnabled, !serverArgs.isReadOnly else { return }
        let point = event.locationInWindow
        let hit = event.cgEvent?.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent) ?? 0
        // Forwarded events can omit the WindowServer ID. Fall back to the
        // frontmost managed window under the press, not the previously focused one.
        let hitWindow = CGWindowID(exactly: hit).flatMap { Window.get(byId: $0) }
        guard let window = hitWindow ?? windowUnderPointer(at: point.withYAxisFlipped),
              let source = window.nodeWorkspace, source.isVisible, !window.isHiddenInCorner,
              window.layoutReason == .standard, !window.isFullscreen,
              let frame = bounds(of: window.windowId), frame.contains(point.withYAxisFlipped) else { return }
        switch window.windowParentCases {
            case .tilingContainer, .floatingWindowsContainer:
                let drag = WindowDrag(window: window, source: source, start: point, frame: frame)
                press = drag
                // Also support holding the title bar still. Elsewhere require
                // a confirmed window move before taking any number shortcuts.
                if point.withYAxisFlipped.y - frame.minY < 32 { drag.armNumbers() }
            default: break
        }
    }

    private static func windowUnderPointer(at point: CGPoint) -> Window? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [NSDictionary] else { return nil }
        for row in windows {
            guard let id = row[kCGWindowNumber] as? CGWindowID, let window = Window.get(byId: id),
                  let rect = row[kCGWindowBounds] as? NSDictionary,
                  CGRect(dictionaryRepresentation: rect)?.contains(point) == true else { continue }
            return window
        }
        return nil
    }

    func hasMoved(to current: CGRect, pointer: CGPoint) -> Bool {
        let dx = pointer.x - start.x, dy = start.y - pointer.y
        let wx = current.minX - frame.minX, wy = current.minY - frame.minY
        return current.size == frame.size && hypot(dx, dy) >= 3 && hypot(wx, wy) >= 3 && dx * wx + dy * wy > 0
    }

    static func dragged(to point: CGPoint, timestamp: TimeInterval) {
        guard let drag = press else { return }
        guard TrayMenuModel.shared.isEnabled, !serverArgs.isReadOnly,
              drag.window.nodeWorkspace === drag.source, drag.source.isVisible else { cancel(); return }
        if !drag.moving {
            // Some apps only emit AXMoved on release. Sample the window bounds
            // until movement is confirmed; hovering then needs no AX/CG calls.
            guard timestamp - drag.lastProbe >= 1.0 / 30 else { return }
            drag.lastProbe = timestamp
            guard let current = bounds(of: drag.window.windowId), current.size == drag.frame.size else { cancel(); return }
            guard drag.hasMoved(to: current, pointer: point) else { return }
            drag.armNumbers()
            drag.beginMove()
        }
        WorkspaceOverlays.shared.trackDrag(from: drag.source, at: point, keyboardTarget: drag.keyboardTarget)
    }

    private func beginMove() {
        moving = true
        currentlyManipulatedWithMouseWindowId = window.windowId
    }

    // Only the number row and keypad are reserved, and only during the grab.
    // Leave command shortcuts, text input outside the gesture and secure input alone.
    private static let numberKeys: [UInt32: String] = {
        var keys: [UInt32: String] = [:]
        for n in 1...9 {
            for name in [String(n), "keypad\(n)"] {
                if let key = keyNotationToKeyCode[name] { keys[key.carbonKeyCode] = String(n) }
            }
        }
        return keys
    }()

    func selectNumber(keyCode: UInt32, flags: CGEventFlags) -> Bool {
        guard flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty,
              let name = Self.numberKeys[keyCode] else { return false }
        keyboardTarget = name
        return true
    }

    private static func handleNumber(_ event: CGEvent) -> Bool {
        guard let drag = press, isLeftMouseButtonDown, TrayMenuModel.shared.isEnabled,
              !serverArgs.isReadOnly, !IsSecureEventInputEnabled(), drag.source.isVisible,
              drag.window.nodeWorkspace === drag.source,
              let code = UInt32(exactly: event.getIntegerValueField(.keyboardEventKeycode)),
              drag.selectNumber(keyCode: code, flags: event.flags) else { return false }
        drag.beginMove()
        // Defer SwiftUI rendering until after the event tap has returned.
        Task { @MainActor in
            guard press === drag else { return }
            WorkspaceOverlays.shared.trackDrag(from: drag.source, at: NSEvent.mouseLocation, keyboardTarget: drag.keyboardTarget)
        }
        return true
    }

    private func armNumbers() {
        guard releaseWatch == nil, !isUnitTest else { return }
        // A cancelled system drag can swallow mouse-up. Never synthesize a drop.
        releaseWatch = Task { [weak self] in
            var missedRelease = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                guard let self, Self.press === self else { return }
                let released = NSEvent.pressedMouseButtons & 1 == 0
                // Allow an already queued mouse-up to commit first.
                if (released && missedRelease) || window.nodeWorkspace !== source {
                    Self.cancel()
                    scheduleCancellableCompleteRefreshSession(.resetManipulatedWithMouse)
                    return
                }
                missedRelease = released
            }
        }
        guard !IsSecureEventInputEnabled(), let tap = unsafe CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
            callback: { _, type, event, _ in
                if type == .keyDown && MainActor.assumeIsolated({ WindowDrag.handleNumber(event) }) { return nil }
                return unsafe Unmanaged.passUnretained(event)
            }, userInfo: nil
        ) else { return }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return
        }
        numberTap = tap
        numberSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    static func observesMove(of id: CGWindowID) -> Bool {
        guard let drag = press, drag.window.windowId == id else { return false }
        if !drag.moving && isLeftMouseButtonDown {
            dragged(to: NSEvent.mouseLocation, timestamp: ProcessInfo.processInfo.systemUptime)
        }
        return true
    }

    static func cancel() {
        defer { press = nil }
        guard let drag = press else { return }
        drag.releaseWatch?.cancel()
        if let source = drag.numberSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap = drag.numberTap { CFMachPortInvalidate(tap) }
        guard drag.moving else { return }
        if currentlyManipulatedWithMouseWindowId == drag.window.windowId { currentlyManipulatedWithMouseWindowId = nil }
        WorkspaceOverlays.shared.endDrag()
    }

    static func mouseUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags) -> Bool {
        defer { cancel() }
        guard let drag = press, drag.moving, let token: RunSessionGuard = .isServerEnabled, !serverArgs.isReadOnly else { return false }
        let target = drag.keyboardTarget ?? WorkspaceOverlays.shared.dropTarget(at: point)
        let location = point.withYAxisFlipped
        Task.startUnstructured { @MainActor in
            try await runLightSession(.globalObserverLeftMouseUp, token) {
                guard TrayMenuModel.shared.isEnabled, !serverArgs.isReadOnly,
                      Window.get(byId: drag.window.windowId) === drag.window,
                      drag.window.nodeWorkspace === drag.source, drag.window.layoutReason == .standard else { return }
                if let target {
                    drag.drop(on: Workspace.get(byName: target), modifiers: modifiers)
                } else {
                    try await moveWithMouse(drag.window, at: location)
                    if drag.window.nodeWorkspace !== drag.source { _ = drag.window.focusWindow() }
                }
            }
        }
        return true
    }

    func drop(on destination: Workspace, modifiers: NSEvent.ModifierFlags) {
        guard window.nodeWorkspace === source else { return }
        let follow = !modifiers.contains(.shift)
        if destination !== source {
            resetClosedWindowsCache()
            _ = moveWindowToWorkspace(window, destination, CmdIoImpl.emptyStdinIgnoringOut,
                                      focusFollowsWindow: follow, failIfNoop: false)
            destination.floatTiledWindows()
            if !follow { _ = source.focusWorkspace() }
        }
        // A floating window must not be stranded with its title bar at the drop zone.
        if window.isFloating || destination.windowMode == .floating {
            let from = source.workspaceMonitor.visibleRect.axFrame
            let to = destination.workspaceMonitor.visibleRect.axFrame
            let restored = frame.offsetBy(dx: to.minX - from.minX, dy: to.minY - from.minY).fitted(to: to)
            window.setAxFrame(restored.origin, restored.size)
        }
    }
}
