import SwiftUI

struct WorkspaceHUD: View {
    struct Item: Identifiable {
        let id: String
        let icons: [NSImage]
        let arrangement: WorkspaceLayout

        @MainActor init(id: String, occupied: Bool, arrangement: WorkspaceLayout = .dwindle) {
            self.id = id
            self.arrangement = arrangement
            icons = occupied ? [NSApp.applicationIconImage] : []
        }

        @MainActor private static let iconCache: NSCache<NSURL, NSImage> = {
            let cache = NSCache<NSURL, NSImage>()
            cache.countLimit = 48
            return cache
        }()

        @MainActor private static func icon(_ window: Window) -> NSImage {
            let app = (window as? MacWindow)?.macApp.nsApp
            if let url = app?.bundleURL, let icon = iconCache.object(forKey: url as NSURL) { return icon }
            guard let icon = app?.icon else { return NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) ?? NSImage() }
            if let url = app?.bundleURL { iconCache.setObject(icon, forKey: url as NSURL) }
            return icon
        }

        @MainActor init(_ workspace: Workspace) {
            id = workspace.name
            arrangement = workspace.arrangement
            icons = workspace.allLeafWindowsRecursive.map { Self.icon($0) }
        }
    }

    // Both drawing and hit testing use the same top-down, panel-local rectangles.
    // Wrap icons within each tile, then wrap whole tiles on narrow displays.
    struct Grid {
        static let padding: CGFloat = 8
        static let summaryWidth: CGFloat = 76
        static let iconSize: CGFloat = 24
        let frames: [CGRect]
        let size: CGSize
        let rows: [[Range<Int>]]

        // Balance the two rows instead of leaving a single icon on the second.
        // Only add further rows if the tile would exceed the available screen width.
        static func iconRows(count: Int, availableWidth: CGFloat) -> [Range<Int>] {
            guard count > 0 else { return [] }
            let preferred = count <= 3 ? count : (count + 1) / 2
            let capacity = ((availableWidth - 18) / (iconSize - 2)).rounded(.down)
            let columns = Int(max(1, min(CGFloat(preferred), capacity)))
            return stride(from: 0, to: count, by: columns).map { $0 ..< min($0 + columns, count) }
        }

        init(items: [Item], maxWidth: CGFloat) {
            let availableWidth = maxWidth - 2 * Self.padding - Self.summaryWidth
            let rows = items.map { Self.iconRows(count: $0.icons.count, availableWidth: availableWidth) }
            self.rows = rows
            let rowCount = max(1, rows.map(\.count).max() ?? 0)
            let height = 72 + CGFloat(rowCount - 1) * (Self.iconSize + 2)
            var boxes: [CGRect] = []
            var x: CGFloat = 0, y: CGFloat = 0, width: CGFloat = 0
            for (item, icons) in zip(items, rows) {
                let label = min(140, CGFloat(item.id.count) * 11 + 40)
                let w = max(76, label, CGFloat(icons.first?.count ?? 0) * (Self.iconSize - 2) + 18)
                if x > 0 && x + w > availableWidth {
                    x = 0
                    y += height + 4
                }
                boxes.append(CGRect(x: x, y: y, width: w, height: height))
                width = max(width, x + w)
                x += w + 4
            }
            frames = boxes
            size = CGSize(width: width, height: y + height)
        }

        func index(at point: CGPoint, in panel: CGRect) -> Int? {
            let local = CGPoint(x: point.x - panel.minX - Self.padding, y: panel.maxY - point.y - Self.padding)
            return frames.firstIndex { $0.contains(local) }
        }
    }

    let items: [Item]
    let selected: String
    let arrangement: WorkspaceLayout
    let count: Int
    let dragging: Bool
    let grid: Grid
    var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var marker

    init(items: [Item], selected: String, arrangement: WorkspaceLayout, count: Int, dragging: Bool = false, maxWidth: CGFloat = .infinity) {
        self.items = items
        self.selected = selected
        self.arrangement = arrangement
        self.count = count
        self.dragging = dragging
        grid = Grid(items: items, maxWidth: maxWidth)
    }

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                ForEach(items.indices, id: \.self) { i in
                    let frame = grid.frames[i]
                    tile(items[i], rows: grid.rows[i], frame: frame).offset(x: frame.minX, y: frame.minY)
                }
            }.frame(width: grid.size.width, height: grid.size.height, alignment: .topLeading)
            VStack(spacing: 5) {
                Text("\(count)").monospacedDigit().font(.system(size: 14, weight: .semibold))
                Text(arrangement.title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(width: Grid.summaryWidth).overlay(alignment: .leading) { Divider().frame(height: 34) }
        }.padding(Grid.padding).hudSurface()
            .animation(reduceMotion || dragging ? nil : .spring(response: 0.27, dampingFraction: 0.84), value: selected)
            .accessibilityElement(children: .ignore).accessibilityLabel("Workspace \(selected), \(arrangement.title), \(count) windows")
    }

    private func tile(_ item: Item, rows: [Range<Int>], frame: CGRect) -> some View {
        let active = item.id == selected
        let target = item.id == hovered
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 3) {
            Text(item.id).font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                .lineLimit(1).truncationMode(.tail).padding(.horizontal, 20)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Text(item.arrangement.initial)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(active || target ? Color.white.opacity(0.78) : Color.secondary)
                        .padding(.trailing, 9)
                }
            VStack(spacing: 2) {
                if rows.isEmpty { Capsule().fill(.primary.opacity(0.25)).frame(width: 10, height: 2) }
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: -2) {
                        ForEach(row, id: \.self) { i in
                            Image(nsImage: item.icons[i]).resizable().interpolation(.high)
                                .frame(width: Grid.iconSize, height: Grid.iconSize)
                                .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                        }
                    }
                }
            }.frame(height: frame.height - 48)
        }.frame(width: frame.width, height: frame.height)
            .foregroundStyle(active || target ? Color.white : Color.primary.opacity(item.icons.isEmpty ? 0.6 : 0.95))
            .background {
                if target { shape.fill(Color.accentColor.gradient).overlay(shape.strokeBorder(.white, lineWidth: 2)) }
                else if active { shape.fill(Color.accentColor.gradient).opacity(dragging ? 0.55 : 1).matchedGeometryEffect(id: "focus", in: marker) }
                else if dragging { shape.fill(.primary.opacity(0.08)) }
            }
    }
}
