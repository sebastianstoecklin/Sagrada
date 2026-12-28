import AppKit

extension Workspace {
    @MainActor
    func layoutWorkspace(scrollingCorner: OptimalHideCorner? = .bottomRightCorner) async throws {
        let corner = tilingStyle == .scrolling ? scrollingCorner : nil
        if corner == nil || windowMode == .floating {
            allLeafWindowsRecursive.forEach { ($0 as? MacWindow)?.unhideFromCorner() }
        }
        floatTiledWindows()
        if corner != nil && windowMode != .floating {
            floatingWindowsContainer.allLeafWindowsRecursive.forEach { ($0 as? MacWindow)?.unhideFromCorner() }
        }
        if isEffectivelyEmpty { return }
        let rect = workspaceMonitor.visibleRectPaddedByOuterGaps
        // If monitors are aligned vertically and the monitor below has smaller width, then macOS may not allow the
        // window on the upper monitor to take full width. rect.height - 1 resolves this problem
        // But I also faced this problem in monitors horizontal configuration. ¯\_(ツ)_/¯
        try await layoutRecursive(rect.topLeftCorner, width: rect.width, height: rect.height - 1, virtual: rect, LayoutContext(self, corner))
    }
}

extension TreeNode {
    @MainActor
    fileprivate func layoutRecursive(_ point: CGPoint, width: CGFloat, height: CGFloat, virtual: Rect, _ context: LayoutContext) async throws {
        let physicalRect = Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height)
        switch nodeCases {
            case .workspace(let workspace):
                lastAppliedLayoutPhysicalRect = physicalRect
                lastAppliedLayoutVirtualRect = virtual
                let root = workspace.rootTilingContainer
                if let corner = context.scrollingCorner {
                    root.lastAppliedLayoutVirtualRect = virtual
                    root.lastAppliedLayoutPhysicalRect = physicalRect
                    let windows = root.allLeafWindowsRecursive
                    let active = root.mostRecentWindowRecursive
                    let strip = ScrollingStrip(
                        width: width, height: height, gap: context.resolvedGaps.inner.get(.h).toDouble(),
                        widths: windows.map(\.scrollingWidth), focus: windows.firstIndex { $0 == active } ?? 0,
                        previous: workspace.scrollOffset,
                    )
                    workspace.scrollOffset = strip.offset
                    let screen = workspace.workspaceMonitor.rect.axFrame
                    let screens = monitorInfos.map { $0.rect.axFrame }
                    for (window, column) in zip(windows, strip.columns) {
                        if window.windowId == currentlyManipulatedWithMouseWindowId { continue }
                        let origin = point.addingXOffset(column.minX)
                        let frame = Rect(topLeftX: origin.x, topLeftY: origin.y, width: column.width, height: height)
                        if !ScrollingStrip.canShow(frame.axFrame, on: screen, among: screens) {
                            window.lastAppliedLayoutVirtualRect = frame
                            window.lastAppliedLayoutPhysicalRect = nil
                            window.isFullscreen = false
                            try await (window as? MacWindow)?.hideInCorner(corner)
                        } else {
                            (window as? MacWindow)?.unhideFromCorner()
                            try await window.layoutRecursive(origin, width: column.width, height: height, virtual: frame, context)
                        }
                    }
                } else {
                    try await root.layoutRecursive(point, width: width, height: height, virtual: virtual, context)
                }
                try await workspace.floatingWindowsContainer.layoutRecursive(point, width: width, height: height, virtual: virtual, context)
            case .floatingWindowsContainer(let container):
                for window in container.children.filterIsInstance(of: Window.self) {
                    if window.windowId == currentlyManipulatedWithMouseWindowId { continue }
                    window.lastAppliedLayoutPhysicalRect = nil
                    window.lastAppliedLayoutVirtualRect = nil
                    try await window.layoutFloatingWindow(context)
                }
            case .window(let window):
                if window.windowId != currentlyManipulatedWithMouseWindowId {
                    lastAppliedLayoutVirtualRect = virtual
                    if window.isFullscreen && window == context.workspace.rootTilingContainer.mostRecentWindowRecursive {
                        lastAppliedLayoutPhysicalRect = nil
                        window.layoutFullscreen(context)
                    } else {
                        lastAppliedLayoutPhysicalRect = physicalRect
                        window.isFullscreen = false
                        window.setAxFrame(point, CGSize(width: width, height: height))
                    }
                }
            case .tilingContainer(let container):
                lastAppliedLayoutPhysicalRect = physicalRect
                lastAppliedLayoutVirtualRect = virtual
                try await container.layoutTiles(point, width: width, height: height, virtual: virtual, context)
            case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
                 .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
                return // Nothing to do for weirdos
        }
    }
}

private struct LayoutContext {
    let workspace: Workspace
    let resolvedGaps: ResolvedGaps
    let scrollingCorner: OptimalHideCorner?

    @MainActor
    init(_ workspace: Workspace, _ corner: OptimalHideCorner?) {
        scrollingCorner = corner
        self.workspace = workspace
        self.resolvedGaps = ResolvedGaps(gaps: config.gaps, monitor: workspace.workspaceMonitor)
    }
}

extension Window {
    @MainActor
    fileprivate func layoutFloatingWindow(_ context: LayoutContext) async throws {
        let workspace = context.workspace
        let windowRect = try await getAxRect(.cancellable) // Probably not idempotent
        if let windowRect, let window = self as? MacWindow, windowRect.axFrame.isOnScreen(monitorInfos.map { $0.rect.axFrame }) {
            window.lastVisibleFrame = windowRect.axFrame
        }
        let currentMonitor = windowRect?.center.monitorApproximation
        if let currentMonitor, let windowRect, workspace != currentMonitor.activeWorkspace {
            let windowTopLeftCorner = windowRect.topLeftCorner
            let xProportion = (windowTopLeftCorner.x - currentMonitor.visibleRect.topLeftX) / currentMonitor.visibleRect.width
            let yProportion = (windowTopLeftCorner.y - currentMonitor.visibleRect.topLeftY) / currentMonitor.visibleRect.height

            let workspaceRect = workspace.workspaceMonitor.visibleRect
            var newX = workspaceRect.topLeftX + xProportion * workspaceRect.width
            var newY = workspaceRect.topLeftY + yProportion * workspaceRect.height

            let windowWidth = windowRect.width
            let windowHeight = windowRect.height
            newX = newX.coerce(in: workspaceRect.minX ... max(workspaceRect.minX, workspaceRect.maxX - windowWidth))
            newY = newY.coerce(in: workspaceRect.minY ... max(workspaceRect.minY, workspaceRect.maxY - windowHeight))

            setAxFrame(CGPoint(x: newX, y: newY), nil)
        }
        if isFullscreen {
            layoutFullscreen(context)
            isFullscreen = false
        }
    }

    @MainActor
    fileprivate func layoutFullscreen(_ context: LayoutContext) {
        let monitorRect = noOuterGapsInFullscreen
            ? context.workspace.workspaceMonitor.visibleRect
            : context.workspace.workspaceMonitor.visibleRectPaddedByOuterGaps
        setAxFrame(monitorRect.topLeftCorner, CGSize(width: monitorRect.width, height: monitorRect.height))
    }
}

extension TilingContainer {
    @MainActor
    fileprivate func layoutTiles(_ point: CGPoint, width: CGFloat, height: CGFloat, virtual: Rect, _ context: LayoutContext) async throws {
        var point = point
        var virtualPoint = virtual.topLeftCorner

        guard let delta = ((orientation == .h ? width : height) - CGFloat(children.sumOfDouble { $0.getWeight(orientation) }))
            .div(children.count) else { return }

        let lastIndex = children.indices.last
        for (i, child) in children.enumerated() {
            child.setWeight(orientation, child.getWeight(orientation) + delta)
            let rawGap = context.resolvedGaps.inner.get(orientation).toDouble()
            // Gaps. Consider 4 cases:
            // 1. Multiple children. Layout first child
            // 2. Multiple children. Layout last child
            // 3. Multiple children. Layout child in the middle
            // 4. Single child   let rawGap = gaps.inner.get(orientation).toDouble()
            let gap = rawGap - (i == 0 ? rawGap / 2 : 0) - (i == lastIndex ? rawGap / 2 : 0)
            try await child.layoutRecursive(
                i == 0 ? point : point.addingOffset(orientation, rawGap / 2),
                width: orientation == .h ? child.hWeight - gap : width,
                height: orientation == .v ? child.vWeight - gap : height,
                virtual: Rect(
                    topLeftX: virtualPoint.x,
                    topLeftY: virtualPoint.y,
                    width: orientation == .h ? child.hWeight : width,
                    height: orientation == .v ? child.vWeight : height,
                ),
                context,
            )
            virtualPoint = orientation == .h ? virtualPoint.addingXOffset(child.hWeight) : virtualPoint.addingYOffset(child.vWeight)
            point = orientation == .h ? point.addingXOffset(child.hWeight) : point.addingYOffset(child.vWeight)
        }
    }
}
