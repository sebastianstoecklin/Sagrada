import SwiftUI

struct WorkspaceHUD: View {
    struct Item: Identifiable {
        let id: String
        let icons: [NSImage]

        @MainActor init(id: String, occupied: Bool) {
            self.id = id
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
            icons = workspace.allLeafWindowsRecursive.map { Self.icon($0) }
        }
    }

    // Both drawing and hit testing use the same top-down, panel-local rectangles.
    // Wrap icons within each tile, then wrap whole tiles on narrow displays.
    struct Grid {
        static let padding: CGFloat = 8
        static let columns = 8
        let frames: [CGRect]
        let size: CGSize
        let iconSize: CGFloat

        init(items: [Item], dragging: Bool, availableWidth: CGFloat) {
            let icon: CGFloat = dragging ? 24 : 19
            iconSize = icon
            var boxes: [CGRect] = []
            var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
            for item in items {
                let n = item.icons.count
                let label = min(140, CGFloat(item.id.count) * 11 + 16)
                let w = max(dragging ? 76 : 44, label, CGFloat(min(n, Self.columns)) * (icon - 2) + 18)
                let h = (dragging ? 72 : 54) + CGFloat(max(0, n - 1) / Self.columns) * (icon + 2)
                if x > 0 && x + w > availableWidth {
                    x = 0
                    y += rowHeight + 4
                    rowHeight = 0
                }
                boxes.append(CGRect(x: x, y: y, width: w, height: h))
                width = max(width, x + w)
                rowHeight = max(rowHeight, h)
                x += w + 4
            }
            frames = boxes
            size = CGSize(width: width, height: y + rowHeight)
        }

        func index(at point: CGPoint, in panel: CGRect) -> Int? {
            let local = CGPoint(x: point.x - panel.minX - Self.padding, y: panel.maxY - point.y - Self.padding)
            return frames.firstIndex { $0.contains(local) }
        }
    }

    let items: [Item]
    let selected: String
    let floating: Bool
    let count: Int
    let dragging: Bool
    let grid: Grid
    var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var marker

    init(items: [Item], selected: String, floating: Bool, count: Int, dragging: Bool = false, maxWidth: CGFloat = .infinity) {
        self.items = items
        self.selected = selected
        self.floating = floating
        self.count = count
        self.dragging = dragging
        grid = Grid(items: items, dragging: dragging, availableWidth: maxWidth - 2 * Grid.padding - (dragging ? 0 : 100))
    }

    var body: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .topLeading) {
                ForEach(items.indices, id: \.self) { i in
                    let frame = grid.frames[i]
                    tile(items[i], frame: frame).offset(x: frame.minX, y: frame.minY)
                }
            }.frame(width: grid.size.width, height: grid.size.height, alignment: .topLeading)
            if !dragging {
                Divider().frame(height: 26).padding(.horizontal, 8)
                Image(systemName: floating ? "macwindow.on.rectangle" : "rectangle.split.2x1")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                Text("\(count)").font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit().padding(.trailing, 10)
            }
        }.padding(Grid.padding).hudSurface()
            .animation(reduceMotion || dragging ? nil : .spring(response: 0.27, dampingFraction: 0.84), value: selected)
            .accessibilityElement(children: .ignore).accessibilityLabel("Workspace \(selected), \(floating ? "Floating" : "Tiling"), \(count) windows")
    }

    private func tile(_ item: Item, frame: CGRect) -> some View {
        let active = item.id == selected
        let target = item.id == hovered
        let shape = RoundedRectangle(cornerRadius: floating ? 18 : 12, style: .continuous)
        return VStack(spacing: 3) {
            Text(item.id).font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                .lineLimit(1).truncationMode(.tail).padding(.horizontal, 5)
            if item.icons.isEmpty {
                Capsule().fill(.primary.opacity(0.25)).frame(width: 10, height: 2).frame(height: grid.iconSize)
            } else {
                VStack(spacing: 2) {
                    ForEach(0 ... (item.icons.count - 1) / Grid.columns, id: \.self) { row in
                        HStack(spacing: -2) {
                            ForEach(row * Grid.columns ..< min(item.icons.count, (row + 1) * Grid.columns), id: \.self) { i in
                                Image(nsImage: item.icons[i]).resizable().interpolation(.high)
                                    .frame(width: grid.iconSize, height: grid.iconSize)
                                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                            }
                        }
                    }
                }
            }
        }.frame(width: frame.width, height: frame.height)
            .foregroundStyle(active || target ? Color.white : Color.primary.opacity(item.icons.isEmpty ? 0.6 : 0.95))
            .background {
                if target { shape.fill(Color.accentColor.gradient).overlay(shape.strokeBorder(.white, lineWidth: 2)) }
                else if active { shape.fill(Color.accentColor.gradient).opacity(dragging ? 0.55 : 1).matchedGeometryEffect(id: "focus", in: marker) }
                else if dragging { shape.fill(.primary.opacity(0.08)) }
            }
    }
}
