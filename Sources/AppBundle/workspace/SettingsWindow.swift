import AppKit
import Common

/// The settings window is the only window we manage in our own process.
/// Never register our PID with MacApp: AX calls into the same process can deadlock.
final class SettingsApplication: AbstractApp, Sendable {
    static let shared = SettingsApplication()
    private init() {}
    let pid = ProcessInfo.processInfo.processIdentifier
    let rawAppBundleId = Bundle.main.bundleIdentifier
    let name: String? = aeroSpaceAppName
    let execPath = Bundle.main.executableURL?.path
    let bundlePath: String? = Bundle.main.bundlePath

    @MainActor func getFocusedWindow(_ cm: CancellationMode) -> Window? {
        guard let node = SettingsWindow.current, node.panel.isKeyWindow, !node.isHiddenInCorner else { return nil }
        return node
    }
}

final class SettingsWindow: Window {
    @MainActor private(set) static var current: SettingsWindow?
    @MainActor let panel: NSWindow
    private var parked = false
    override var isHiddenInCorner: Bool { parked }

    @MainActor private init(_ panel: NSWindow, id: CGWindowID, workspace: Workspace) {
        self.panel = panel
        let binding = unbindAndGetBindingDataForNewTilingWindow(workspace, window: nil)
        super.init(id: id, SettingsApplication.shared, lastFloatingSize: panel.frame.size, parent: binding.parent,
                   adaptiveWeight: binding.adaptiveWeight, index: binding.index)
        workspace.alignIncomingPair(self)
    }

    @MainActor @discardableResult
    static func attach(_ panel: NSWindow, to workspace: Workspace) -> SettingsWindow? {
        if let current { return current.panel === panel ? current : nil }
        guard let id = CGWindowID(exactly: panel.windowNumber), id > 0 else { return nil }
        resetClosedWindowsCache()
        let node = SettingsWindow(panel, id: id, workspace: workspace)
        current = node
        return node
    }

    @MainActor func detach() {
        guard Self.current === self else { return }
        let workspace = nodeWorkspace
        let wasFocused = focus.windowOrNil === self
        Self.current = nil
        if isBound { unbindFromParent() }
        resetClosedWindowsCache()
        if wasFocused, let workspace, workspace.isVisible {
            _ = workspace.focusWorkspace()
            if !isUnitTest { focus.windowOrNil?.nativeFocus() }
        }
    }

    @MainActor override func getTitle(_ cm: CancellationMode) async throws -> String { panel.title }
    @MainActor override func getAxSize(_ cm: CancellationMode) async throws -> CGSize? { panel.frame.size }
    @MainActor override func getAxRect(_ cm: CancellationMode) async throws -> Rect? { panel.frame.monitorFrameNormalized() }
    @MainActor override func isMacosFullscreen(_ cm: CancellationMode) async throws -> Bool { panel.styleMask.contains(.fullScreen) }
    @MainActor override func isMacosMinimized(_ cm: CancellationMode) async throws -> Bool { panel.isMiniaturized }

    @MainActor override func setAxFrame(_ topLeft: CGPoint?, _ size: CGSize?) {
        guard isBound, !panel.inLiveResize, !panel.styleMask.contains(.fullScreen) else { return }
        let current = panel.frame.monitorFrameNormalized().axFrame
        let requested = CGRect(origin: topLeft ?? current.origin, size: size ?? current.size)
        let frame = WorkspaceOverlays.appKitFrame(requested, primaryHeight: mainMonitorInfo.height)
        if !frame.isEmpty, panel.frame != frame { panel.setFrame(frame, display: true, animate: false) }
    }

    // Unlike another app's window, we can hide this one without parking it
    // offscreen, changing the saved frame, or writing to the recovery journal.
    @MainActor override func hideInCorner(_ corner: OptimalHideCorner) async throws {
        guard !parked, isBound else { return }
        parked = true
        panel.orderOut(nil)
    }

    @MainActor override func unhideFromCorner() {
        guard parked, isBound else { return }
        parked = false
        panel.orderFront(nil)
    }

    @MainActor override func nativeFocus() {
        guard isBound else { return }
        unhideFromCorner()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    @MainActor override func setNativeFullscreen(_ value: Bool) {
        if panel.styleMask.contains(.fullScreen) != value { panel.toggleFullScreen(nil) }
    }

    @MainActor override func setNativeMinimized(_ value: Bool) {
        if value { panel.miniaturize(nil) } else { panel.deminiaturize(nil) }
    }

    @MainActor override func closeAxWindow() { panel.performClose(nil) }
}
