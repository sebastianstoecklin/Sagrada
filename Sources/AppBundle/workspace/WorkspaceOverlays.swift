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
    private var lastArrangement: WorkspaceLayout?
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
    private var draw: Task<Void, Never>?
    private lazy var ring = overlay()
    private lazy var outline: CAShapeLayer = {
        let shape = CAShapeLayer()
        shape.fillRule = .evenOdd
        ring.contentView?.layer?.addSublayer(shape)
        return shape
    }()
    private lazy var hud = NSPanelHud()
    private var hudView: NSHostingView<WorkspaceHUD>?
    private var dragScreen: CGRect?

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
        guard dragScreen == nil else { return }
        let prefs = WorkspacePreferences.shared
        let workspace = focus.workspace
        if prefs.hud, let lastWorkspace, lastWorkspace != workspace.name || lastArrangement != workspace.arrangement {
            showHUD(workspace)
        }
        lastWorkspace = workspace.name
        lastArrangement = workspace.arrangement
        if !prefs.hud { hud.dismissHUD() }
        let settings = config.borders
        let width = CGFloat(settings.width)
        guard currentlyManipulatedWithMouseWindowId == nil, settings.enabled, width > 0, workspace.windowMode == .tiling,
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
        guard dragScreen == nil else { return }
        let prefs = WorkspacePreferences.shared
        presentHUD(workspace, on: workspace.workspaceMonitor, top: top ?? prefs.hudTop, duration: duration ?? prefs.hudDuration)
    }

    // Keep a stable snapshot throughout a drag. The HUD is passive: AppKit must
    // continue delivering the drag and mouse-up to the original application.
    func trackDrag(from workspace: Workspace, at point: CGPoint, keyboardTarget: String?) {
        let monitor = point.withYAxisFlipped.monitorApproximation
        let missingTarget = keyboardTarget.map { name in hudView?.rootView.items.contains { $0.id == name } != true } ?? false
        if dragScreen != monitor.visibleRect.axFrame || missingTarget {
            draw?.cancel()
            ring.orderOut(nil)
            dragScreen = monitor.visibleRect.axFrame
            presentHUD(workspace, on: monitor, top: true, duration: nil, keyboardTarget: keyboardTarget)
        }
        let hovered = keyboardTarget ?? dropTarget(at: point)
        if hudView?.rootView.hovered != hovered { hudView?.rootView.hovered = hovered }
    }

    func dropTarget(at point: CGPoint) -> String? {
        guard dragScreen != nil, let content = hudView?.rootView else { return nil }
        if let index = content.grid.index(at: point, in: hud.frame) { return content.items[index].id }
        if #available(macOS 14.4, *) { return WorkspaceStatusItem.shared.workspaceName(at: point) }
        return nil
    }

    func endDrag() {
        guard dragScreen != nil else { return }
        dragScreen = nil
        hud.dismissHUD()
    }

    private func presentHUD(_ workspace: Workspace, on monitor: MonitorInfo, top: Bool, duration: Double?, keyboardTarget: String? = nil) {
        let screen = Self.appKitFrame(monitor.visibleRect.axFrame, primaryHeight: mainMonitorInfo.height)
        let dragging = dragScreen != nil
        var items = Workspace.all.filter {
            $0 === workspace || $0.isVisible || !$0.isEffectivelyEmpty || config.persistentWorkspaces.contains($0.name)
        }.map { WorkspaceHUD.Item($0) }
        // A number can address an empty, nonpersistent workspace. Preview it
        // without creating a real workspace until the mouse is released.
        if let keyboardTarget, !items.contains(where: { $0.id == keyboardTarget }) {
            items.append(.init(id: keyboardTarget, occupied: false, arrangement: Workspace.previewLayout(keyboardTarget)))
        }
        let content = WorkspaceHUD(items: items, selected: workspace.name, arrangement: workspace.arrangement,
                                   count: workspace.allLeafWindowsRecursive.count, dragging: dragging, maxWidth: screen.width - 32)
        let host = hudView ?? NSHostingView(rootView: content)
        if hudView == nil { hudView = host; hud.contentView = host }
        host.rootView = content
        let size = host.fittingSize
        let frame = top ? hud.topFrame(size: size, screen: screen)
            : CGRect(x: screen.midX - size.width / 2, y: screen.minY + 32, width: size.width, height: size.height)
        hud.level = dragging ? .statusBar : .floating
        hud.present(at: frame, for: duration)
    }

    func hide() {
        WindowDrag.cancel()
        draw?.cancel()
        ring.orderOut(nil)
        hud.dismissHUD()
    }
}
