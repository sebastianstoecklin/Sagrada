import AppKit
import Common
import SwiftUI

@MainActor
final class WorkspaceOverlays {
    static let shared = WorkspaceOverlays()
    private var lastWorkspace: String?
    private var hideHUD: Task<Void, Never>?
    private var draw: Task<Void, Never>?
    private lazy var ring = overlay()
    private lazy var hud = overlay()
    private var hudView: NSHostingView<WorkspaceHUD>?

    private func overlay() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .canJoinAllSpaces]
        panel.contentView?.wantsLayer = true
        return panel
    }

    static func appKitFrame(_ ax: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: ax.minX, y: primaryHeight - ax.maxY, width: ax.width, height: ax.height)
    }

    static func allowed(_ name: String, by settings: BordersConfig) -> Bool {
        func entries(_ text: String) -> [String] {
            text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        }
        let whitelist = entries(settings.whitelist)
        return !entries(settings.blacklist).contains(name.lowercased()) && (whitelist.isEmpty || whitelist.contains(name.lowercased()))
    }

    func update() {
        guard !isUnitTest, !serverArgs.isReadOnly else { return }
        draw?.cancel()
        guard TrayMenuModel.shared.isEnabled else { hide(); return }
        let prefs = WorkspacePreferences.shared
        let workspace = focus.workspace
        if lastWorkspace != nil && lastWorkspace != workspace.name && prefs.hud { showHUD(workspace) }
        lastWorkspace = workspace.name
        if !prefs.hud { hud.orderOut(nil) }
        let settings = config.borders
        let width = CGFloat(prefs.width ?? settings.width)
        guard prefs.border ?? settings.enabled, width > 0, workspace.windowMode == .tiling,
              let window = focus.windowOrNil as? MacWindow, window.layoutReason == .standard,
              !window.isFullscreen, !window.isHiddenInCorner, Self.allowed(window.macApp.name ?? "", by: settings) else {
            ring.orderOut(nil)
            return
        }
        draw = Task {
            guard let rect = try? await window.getAxRect(.cancellable), !Task.isCancelled,
                  focus.windowOrNil === window, workspace.isVisible, !window.isHiddenInCorner,
                  window.macApp.nsApp.isActive, rect.width > 0, rect.height > 0 else {
                if !Task.isCancelled { ring.orderOut(nil) }
                return
            }
            let frame = Self.appKitFrame(rect.axFrame, primaryHeight: mainMonitorInfo.height).insetBy(dx: -width, dy: -width)
            let color = prefs.color ?? settings.activeColor
            let argb = UInt32(color.dropFirst(2), radix: 16) ?? 0xffe2e2e3
            func component(_ shift: Int) -> CGFloat { CGFloat((argb >> shift) & 255) / 255 }
            let layer = ring.contentView?.layer
            layer?.borderColor = NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: component(24)).cgColor
            layer?.borderWidth = width
            layer?.cornerRadius = settings.style == "square" ? 0 : 10 + width
            if ring.frame != frame { ring.setFrame(frame, display: true) }
            ring.order(.above, relativeTo: Int(window.windowId))
        }
    }

    func showHUD(_ workspace: Workspace) {
        hideHUD?.cancel()
        let monitor = workspace.workspaceMonitor
        let screen = Self.appKitFrame(monitor.visibleRect.axFrame, primaryHeight: mainMonitorInfo.height)
        hud.level = .floating
        hud.hasShadow = true
        let prefs = WorkspacePreferences.shared
        let local = Workspace.all.filter {
            $0 === workspace || ($0.workspaceMonitor.rect.topLeftCorner == monitor.rect.topLeftCorner &&
                (!$0.isEffectivelyEmpty || config.persistentWorkspaces.contains($0.name)))
        }
        let limit = max(1, min(9, Int((screen.width - 110) / 82)))
        let start = max(0, min((local.firstIndex(of: workspace) ?? 0) - limit / 2, local.count - limit))
        let items = local.dropFirst(start).prefix(limit).map { WorkspaceHUD.Item(id: $0.name, occupied: !$0.isEffectivelyEmpty) }
        let content = WorkspaceHUD(items: items, selected: workspace.name, floating: workspace.windowMode == .floating,
                                   count: workspace.allLeafWindowsRecursive.count)
        let host = hudView ?? NSHostingView(rootView: content)
        if hudView == nil { hudView = host; hud.contentView = host }
        host.rootView = content
        let size = host.fittingSize
        let y = prefs.hudTop ? screen.maxY - size.height - 24 : screen.minY + 32
        hud.setFrame(CGRect(x: screen.midX - size.width / 2, y: y, width: size.width, height: size.height).integral, display: true)
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !hud.isVisible && motion { hud.alphaValue = 0 }
        hud.orderFrontRegardless()
        fadeHUD(to: 1, animated: motion)
        hideHUD = Task {
            try? await Task.sleep(for: .seconds(prefs.hudDuration))
            guard !Task.isCancelled else { return }
            fadeHUD(to: 0, animated: motion)
            if motion { try? await Task.sleep(for: .milliseconds(180)) }
            if !Task.isCancelled { hud.orderOut(nil) }
        }
    }

    private func fadeHUD(to alpha: CGFloat, animated: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.16 : 0
            hud.animator().alphaValue = alpha
        }
    }

    func hide() {
        draw?.cancel()
        hideHUD?.cancel()
        ring.orderOut(nil)
        hud.orderOut(nil)
    }
}
