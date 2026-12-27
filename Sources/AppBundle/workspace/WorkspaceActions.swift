import AppKit
import Common
import HotKey

enum LogicalSlot {
    static func replacement(known: Set<UInt32>, listed: Set<UInt32>, focused: UInt32) -> UInt32? {
        let departed = known.subtracting(listed)
        guard departed.count == 1, listed.subtracting(known) == [focused] else { return nil }
        return departed.first
    }

    static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        !a.isEmpty && !b.isEmpty && abs(a.minX - b.minX) <= 3 && abs(a.minY - b.minY) <= 3 &&
            abs(a.width - b.width) <= 3 && abs(a.height - b.height) <= 3
    }
}

@MainActor
func workspaceAction(_ action: @escaping @MainActor () async throws -> Void) {
    guard let token: RunSessionGuard = .isServerEnabled, !serverArgs.isReadOnly, !isUnitTest else { return }
    Task { @MainActor in
        do { try await runLightSession(.menuBarButton, token, body: action) }
        catch is CancellationError { }
        catch { NSLog("Workspace action: %@", error.localizedDescription) }
    }
}

struct SwipeAccumulator {
    private var distance = CGPoint.zero
    private var fired = false

    mutating func push(dx: CGFloat, dy: CGFloat, began: Bool) -> CGFloat? {
        if began { self = SwipeAccumulator() }
        guard !fired else { return nil }
        distance.x += dx
        distance.y += dy
        guard max(abs(distance.x), abs(distance.y)) >= 90 else { return nil }
        fired = true
        return abs(distance.x) > abs(distance.y) * 1.5 ? distance.x : nil
    }
}

@MainActor
final class WorkspaceSwipe {
    static let shared = WorkspaceSwipe()
    private var monitor: Any?
    private var gesture = SwipeAccumulator()
    private var wakeObserver: NSObjectProtocol?
    private(set) var hasDirectInput = false

    static func destination(_ names: [String], from: String, deltaX: CGFloat, deltaY: CGFloat, reverse: Bool) -> String? {
        guard abs(deltaX) > abs(deltaY), let i = names.firstIndex(of: from) else { return nil }
        let next = i + ((deltaX < 0) != reverse ? 1 : -1)
        return names.indices.contains(next) ? names[next] : nil
    }

    func enable(_ enabled: Bool) {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        let center = NSWorkspace.shared.notificationCenter
        if let wakeObserver { center.removeObserver(wakeObserver); self.wakeObserver = nil }
        TrackpadContacts.stop()
        hasDirectInput = false
        gesture = SwipeAccumulator()
        guard enabled, !isUnitTest, !serverArgs.isReadOnly else { return }
        hasDirectInput = TrackpadContacts.start()
        wakeObserver = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in WorkspaceSwipe.shared.enable(WorkspacePreferences.shared.swipe) }
        }
        // Never subscribe to both sources for the same swipe.
        let events: NSEvent.EventTypeMask = hasDirectInput ? .scrollWheel : [.swipe, .scrollWheel]
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) { @MainActor event in
            if event.type == .swipe {
                self.switchWorkspace(dx: event.deltaX, dy: event.deltaY)
            } else if event.modifierFlags.contains(.control), event.hasPreciseScrollingDeltas,
                      event.momentumPhase.isEmpty, !event.phase.isEmpty,
                      let delta = self.gesture.push(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, began: event.phase.contains(.began)) {
                self.switchWorkspace(dx: delta, dy: 0)
            }
        }
    }

    func switchWorkspace(dx: CGFloat, dy: CGFloat) {
        let prefs = WorkspacePreferences.shared
        guard prefs.swipe, TrayMenuModel.shared.isEnabled, activeMode == mainModeId else { return }
        let monitor = mouseLocation.monitorApproximation
        let current = monitor.activeWorkspace
        let names = Workspace.all.filter {
            $0.workspaceMonitor.rect.topLeftCorner == monitor.rect.topLeftCorner &&
                ($0 == current || !$0.isEffectivelyEmpty || (!prefs.skipEmpty && config.persistentWorkspaces.contains($0.name)))
        }.map(\.name)
        guard let target = Self.destination(names, from: current.name, deltaX: dx, deltaY: dy, reverse: prefs.reverseSwipe) else {
            if prefs.hud, abs(dx) > abs(dy) { WorkspaceOverlays.shared.showHUD(current) }
            return
        }
        workspaceAction { _ = Workspace.get(byName: target).focusWorkspace() }
    }
}

/// One logical slot. Hiding uses native minimize, so a crash cannot strand the scratchpad.
@MainActor
final class Scratchpad: ObservableObject {
    static let shared = Scratchpad()
    @Published private(set) var slot: UUID?
    private var origin: String?
    private var wasFloating = false
    private var originalFrame: CGRect?
    private var keys: [HotKey] = []
    private var busy = false
    private var window: MacWindow? { MacWindow.allWindows.first { contains($0) } }
    func contains(_ window: MacWindow) -> Bool { slot == window.slot }

    func syncKeys(_ bindings: [String: HotkeyBinding], enabled: Bool) {
        keys.forEach { $0.isPaused = true }
        keys.removeAll()
        guard enabled, !isUnitTest, !serverArgs.isReadOnly, WorkspacePreferences.shared.scratchKeys else { return }
        for action in [UtilityShortcut.scratchpad, .store] {
            guard let (flags, code) = config.shortcuts.resolved(action, unlessBound: bindings) else { continue }
            keys.append(HotKey(key: code, modifiers: flags) { Scratchpad.shared.perform(action == .store ? .assign : .toggle) })
        }
    }

    enum Action { case assign, toggle, release }
    func perform(_ action: Action) {
        workspaceAction { [self] in
            guard !busy else { return }
            busy = true
            defer { busy = false }
            resetClosedWindowsCache()
            switch action {
                case .assign:
                    guard let next = focus.windowOrNil as? MacWindow, let source = next.nodeWorkspace,
                          next.layoutReason == .standard else { return }
                    if let old = window {
                        try await restore(old)
                        if old === next || slot != nil { return }
                    }
                    let floating = next.isFloating
                    let frame = try await next.getAxRect(.nonCancellable)?.axFrame
                    guard next.nodeWorkspace === source, try await setHidden(true, next) else { return }
                    slot = next.slot
                    origin = source.name
                    wasFloating = floating
                    originalFrame = frame
                    next.isFullscreen = false
                    next.layoutReason = .macos(prevParentKind: .floatingWindowsContainer)
                    next.bind(to: macosMinimizedWindowsContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
                case .toggle:
                    guard let window else { slot = nil; NSSound.beep(); return }
                    let workspace = focus.workspace
                    let minimized = try await window.isMacosMinimized(.nonCancellable)
                    if window.nodeWorkspace == workspace && !window.isHiddenInCorner && focus.windowOrNil === window && !minimized {
                        _ = try await setHidden(true, window)
                    } else if try await setHidden(false, window) {
                        present(window, on: workspace)
                    }
                case .release:
                    if let window { try await restore(window) } else { slot = nil }
            }
        }
    }

    private func setHidden(_ hidden: Bool, _ window: MacWindow) async throws -> Bool {
        guard try await window.macApp.setScratchpadMinimized(window.windowId, hidden),
              MacWindow.allWindowsMap[window.windowId] === window else { NSSound.beep(); return false }
        return true
    }

    private func present(_ window: MacWindow, on workspace: Workspace) {
        window.layoutReason = .standard
        window.bindAsFloatingWindow(to: workspace)
        window.unhideFromCorner()
        let screen = workspace.workspaceMonitor.visibleRect.axFrame
        let frame = screen.insetBy(dx: screen.width * 0.125, dy: screen.height * 0.125)
        window.lastFloatingSize = frame.size
        window.setAxFrame(frame.origin, frame.size)
        _ = window.focusWindow()
        window.nativeFocus()
    }

    private func restore(_ window: MacWindow) async throws {
        guard try await setHidden(false, window) else { return }
        let workspace = origin.map { Workspace.get(byName: $0) } ?? focus.workspace
        window.layoutReason = .standard
        if wasFloating || workspace.windowMode == .floating {
            window.bindAsFloatingWindow(to: workspace)
            if let originalFrame {
                let rect = originalFrame.fitted(to: workspace.workspaceMonitor.visibleRect.axFrame)
                window.lastFloatingSize = rect.size
                window.setAxFrame(rect.origin, rect.size)
            }
        } else {
            try await window.relayoutWindow(on: workspace, .nonCancellable, forceTile: true)
        }
        slot = nil
        origin = nil
    }

    func reconcile() {
        if slot != nil && window == nil { slot = nil; origin = nil }
    }
}
