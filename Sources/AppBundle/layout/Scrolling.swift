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
        var x: CGFloat = 0
        let frames = widths.map { requested in
            let size = min(width, max(1, requested ?? (width - gap) / 2))
            defer { x += size + gap }
            return CGRect(x: x, y: 0, width: size, height: height)
        }
        var start = min(previous, max(0, x - gap - width))
        if frames.indices.contains(focus) {
            let active = frames[focus]
            start = max(active.maxX - width, min(start, active.minX))
        }
        offset = start
        columns = frames.map { $0.offsetBy(dx: -start, dy: 0) }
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
