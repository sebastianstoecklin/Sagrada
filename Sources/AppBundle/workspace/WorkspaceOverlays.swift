import AppKit
import Common

@MainActor
final class WorkspaceOverlays {
    static let shared = WorkspaceOverlays()
    private var lastWorkspace: String?
    private var hideHUD: Task<Void, Never>?
    private var draw: Task<Void, Never>?
    private lazy var ring = overlay()
    private lazy var hud = overlay()
    private lazy var label = NSTextField(labelWithString: "")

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
        hud.contentView?.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.82).cgColor
        hud.contentView?.layer?.cornerRadius = 21
        if unsafe label.superview == nil { hud.contentView?.addSubview(label) }
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .white
        let count = workspace.allLeafWindowsRecursive.count
        label.stringValue = "\(workspace.name)   ·   \(workspace.windowMode.title)   ·   \(count) \(count == 1 ? "window" : "windows")"
        label.sizeToFit()
        label.setFrameOrigin(CGPoint(x: 20, y: (42 - label.frame.height) / 2))
        let width = label.frame.width + 40
        hud.setFrame(CGRect(x: screen.midX - width / 2, y: screen.minY + 36, width: width, height: 42), display: true)
        hud.orderFrontRegardless()
        hideHUD = Task {
            try? await Task.sleep(for: .milliseconds(850))
            if !Task.isCancelled { hud.orderOut(nil) }
        }
    }

    func hide() {
        draw?.cancel()
        hideHUD?.cancel()
        ring.orderOut(nil)
        hud.orderOut(nil)
    }
}
