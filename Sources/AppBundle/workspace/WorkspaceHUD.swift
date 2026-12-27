import SwiftUI

struct WorkspaceHUD: View {
    struct Item: Identifiable {
        let id: String
        let icons: [NSImage]
        let count: Int

        @MainActor init(id: String, occupied: Bool) {
            self.id = id
            count = occupied ? 1 : 0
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
            let windows = workspace.allLeafWindowsRecursive
            count = windows.count
            icons = windows.prefix(3).map { window in
                Self.icon(window)
            }
        }
    }
    let items: [Item]
    let selected: String
    let floating: Bool
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var marker

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                let active = item.id == selected
                VStack(spacing: 3) {
                    Text(item.id).font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                        .lineLimit(1).truncationMode(.tail)
                    HStack(spacing: 2) {
                        HStack(spacing: -4) {
                            ForEach(item.icons.indices, id: \.self) { i in
                                Image(nsImage: item.icons[i]).resizable().interpolation(.high).frame(width: 19, height: 19)
                                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                            }
                        }
                        if item.count > item.icons.count {
                            Text("+\(item.count - item.icons.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        } else if item.count == 0 {
                            Capsule().fill(.primary.opacity(0.25)).frame(width: 10, height: 2)
                        }
                    }.frame(height: 19)
                }.padding(.horizontal, 7).frame(minWidth: 44, maxWidth: 94).fixedSize(horizontal: true, vertical: false).frame(height: 54)
                    .foregroundStyle(active ? Color.white : Color.primary.opacity(item.count > 0 ? 0.95 : 0.5))
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: floating ? 18 : 12, style: .continuous)
                                .fill(Color.accentColor.gradient).matchedGeometryEffect(id: "focus", in: marker)
                        }
                    }

            }
            Divider().frame(height: 22).padding(.horizontal, 8)
            Image(systemName: floating ? "macwindow.on.rectangle" : "rectangle.split.2x1")
                .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            Text("\(count)").font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit().padding(.trailing, 10)
        }.padding(8).sagradaGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .animation(reduceMotion ? nil : .spring(response: 0.27, dampingFraction: 0.84), value: selected)
            .accessibilityElement(children: .ignore).accessibilityLabel("Workspace \(selected), \(floating ? "Floating" : "Tiling"), \(count) windows")
    }
}
