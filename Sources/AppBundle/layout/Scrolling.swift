import AppKit
import Common

enum TilingStyle: String, CaseIterable, Sendable {
    case dwindle, scrolling
}

/// The split tree remains intact. Its leaves, in order, form one horizontal strip.
struct ScrollingStrip {
    let offset: CGFloat
    let columns: [CGRect]

    init(width: CGFloat, height: CGFloat, gap: CGFloat, widths: [CGFloat?], focus: Int, previous: CGFloat) {
        // Omarchy uses 49% columns. On smaller displays reserve enough room
        // for an actual glimpse of each neighbor beyond the inter-window gap.
        let inset = min(width * 0.08, max(gap + 26, width * 0.01 + gap / 2))
        let viewport = width - 2 * inset
        // Keep this automatic: adding/removing a second tile must not save a manual width.
        let defaultWidth = widths.count == 1 ? viewport : (viewport - gap) / 2
        var x: CGFloat = 0
        let frames = widths.map { requested in
            let size = min(width, max(1, requested ?? defaultWidth))
            defer { x += size + gap }
            return CGRect(x: x, y: 0, width: size, height: height)
        }
        let content = max(0, x - gap)
        var start = min(previous, max(0, content - viewport))
        if frames.indices.contains(focus) {
            let active = frames[focus]
            start = active.width > viewport ? active.midX - viewport / 2
                : max(active.maxX - viewport, min(start, active.minX))
        }
        offset = start
        let margin = max(inset, (width - content) / 2)
        columns = frames.map { $0.offsetBy(dx: margin - start, dy: 0) }
    }

    /// AX moves whole windows, so only expose previews at free display edges.
    static func canShow(_ frame: CGRect, on screen: CGRect, among screens: [CGRect]) -> Bool {
        guard frame.intersection(screen).width > 2 else { return false }
        return !screens.contains { $0 != screen && !$0.intersection(frame).isEmpty }
    }
}

extension Workspace {
    @MainActor
    func scrollingNeighbor(of window: Window, direction: CardinalDirection, wrap: Bool) -> Window? {
        let windows = rootTilingContainer.allLeafWindowsRecursive
        guard direction.orientation == .h, let index = windows.firstIndex(of: window) else { return nil }
        let next = index + direction.focusOffset
        return wrap ? windows.get(wrappingIndex: next) : windows.getOrNil(atIndex: next)
    }
}
