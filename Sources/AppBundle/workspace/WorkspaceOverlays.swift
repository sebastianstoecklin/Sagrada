import AppKit
import Common
import SwiftUI
import PrivateApi

struct FocusRingCorners: Equatable {
    let topLeft, topRight, bottomRight, bottomLeft: CGFloat

    init(windowID: CGWindowID) {
        let corners = SagradaWindowCornerRadii(windowID)
        if corners.available {
            self.init(corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft)
        } else {
            let fallback: CGFloat
            if #available(macOS 26, *) { fallback = 16 } else { fallback = 10 }
            self.init(fallback, fallback, fallback, fallback)
        }
    }

    init(_ topLeft: CGFloat, _ topRight: CGFloat, _ bottomRight: CGFloat, _ bottomLeft: CGFloat) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    // Both paths are built in top-down window coordinates. The inside edge stays
    // on the actual window; growing the outside must not round square corners.
    func path(size: CGSize, width: CGFloat) -> CGPath {
        let bounds = CGRect(origin: .zero, size: size)
        let window = bounds.insetBy(dx: width, dy: width)
        let limit = min(window.width, window.height) / 2
        let path = CGMutablePath()
        guard limit > 0 else { return path }
        for inset in [CGFloat.zero, width] {
            let rect = bounds.insetBy(dx: inset, dy: inset)
            func radius(_ r: CGFloat) -> CGFloat { r > 0 ? min(limit, r) + (width - inset) : 0 }
            let tl = radius(topLeft), tr = radius(topRight), br = radius(bottomRight), bl = radius(bottomLeft)
            if #available(macOS 14, *) {
                let shape = UnevenRoundedRectangle(topLeadingRadius: tl, bottomLeadingRadius: bl,
                                                   bottomTrailingRadius: br, topTrailingRadius: tr, style: .continuous)
                path.addPath(shape.path(in: rect).cgPath)
            } else {
                let a = CGPoint(x: rect.minX, y: rect.minY), b = CGPoint(x: rect.maxX, y: rect.minY)
                let c = CGPoint(x: rect.maxX, y: rect.maxY), d = CGPoint(x: rect.minX, y: rect.maxY)
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                for (corner, next, r) in [(b, c, tr), (c, d, br), (d, a, bl), (a, b, tl)] {
                    if r == 0 { path.addLine(to: corner) } else { path.addArc(tangent1End: corner, tangent2End: next, radius: r) }
                }
                path.closeSubpath()
            }
        }
        return path
    }
}

@MainActor
final class WorkspaceOverlays {
    static let shared = WorkspaceOverlays()
    private var lastWorkspace: String?
    private weak var measuredWindow: MacWindow?
    private var measuredAt = ContinuousClock.now
    private var measuredCorners: FocusRingCorners?
    private var rendered: RingState?
    private struct RingState: Equatable {
        let id: CGWindowID
        let frame: CGRect
        let corners: FocusRingCorners
        let width, scale: CGFloat
        let color: UInt32
    }
    private var hideHUD: Task<Void, Never>?
    private var draw: Task<Void, Never>?
    private lazy var ring = overlay()
    private lazy var outline: CAShapeLayer = {
        let shape = CAShapeLayer()
        shape.fillRule = .evenOdd
        ring.contentView?.layer?.addSublayer(shape)
        return shape
    }()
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
        let width = CGFloat(settings.width)
        guard settings.enabled, width > 0, workspace.windowMode == .tiling,
              let window = focus.windowOrNil as? MacWindow, case .tilingContainer = window.windowParentCases,
              window.layoutReason == .standard,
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
            let color = settings.activeColor
            let argb = UInt32(color.dropFirst(2), radix: 16) ?? 0xffe2e2e3
            func component(_ shift: Int) -> CGFloat { CGFloat((argb >> shift) & 255) / 255 }
            let corners: FocusRingCorners
            if measuredWindow === window, let measuredCorners, measuredAt.duration(to: .now) < .seconds(1) {
                corners = measuredCorners
            } else {
                corners = FocusRingCorners(windowID: window.windowId)
                measuredCorners = corners
                measuredAt = .now
                measuredWindow = window
            }
            let state = RingState(id: window.windowId, frame: frame, corners: corners, width: width, scale: ring.backingScaleFactor, color: argb)
            if rendered == state, ring.isVisible { return }
            rendered = state
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if ring.frame != frame { ring.setFrame(frame, display: true) }
            outline.frame = CGRect(origin: .zero, size: frame.size)
            outline.contentsScale = ring.backingScaleFactor
            outline.fillColor = NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: component(24)).cgColor
            let path = corners.path(size: frame.size, width: width)
            let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: frame.height)
            let transformed = CGMutablePath()
            transformed.addPath(path, transform: ring.contentView?.isFlipped == true ? .identity : flip)
            outline.path = transformed
            CATransaction.commit()
            ring.order(.above, relativeTo: Int(window.windowId))
        }
    }

    func showHUD(_ workspace: Workspace, top: Bool? = nil, duration: Double? = nil) {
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
        let limit = max(1, min(9, Int((screen.width - 110) / 98)))
        let start = max(0, min((local.firstIndex(of: workspace) ?? 0) - limit / 2, local.count - limit))
        let items = local.dropFirst(start).prefix(limit).map { WorkspaceHUD.Item($0) }
        let content = WorkspaceHUD(items: items, selected: workspace.name, floating: workspace.windowMode == .floating,
                                   count: workspace.allLeafWindowsRecursive.count)
        let host = hudView ?? NSHostingView(rootView: content)
        if hudView == nil { hudView = host; hud.contentView = host }
        host.rootView = content
        let size = host.fittingSize
        let y = (top ?? prefs.hudTop) ? screen.maxY - size.height - 24 : screen.minY + 32
        hud.setFrame(CGRect(x: screen.midX - size.width / 2, y: y, width: size.width, height: size.height).integral, display: true)
        let motion = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !hud.isVisible && motion { hud.alphaValue = 0 }
        hud.orderFrontRegardless()
        fadeHUD(to: 1, animated: motion)
        hideHUD = Task {
            try? await Task.sleep(for: .seconds(duration ?? prefs.hudDuration))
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
