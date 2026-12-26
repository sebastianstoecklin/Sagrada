import SwiftUI

struct WorkspaceHUD: View {
    struct Item: Identifiable {
        let id: String
        let occupied: Bool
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
                Text(item.id).font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                    .lineLimit(1).truncationMode(.tail).frame(minWidth: 34, maxWidth: 78).fixedSize(horizontal: true, vertical: false).frame(height: 36)
                    .foregroundStyle(active ? Color.white : Color.primary.opacity(item.occupied ? 0.95 : 0.5))
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: floating ? 18 : 12, style: .continuous)
                                .fill(Color.accentColor.gradient).matchedGeometryEffect(id: "focus", in: marker)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if item.occupied && !active { Circle().fill(.secondary).frame(width: 4, height: 4).padding(.bottom, 1) }
                    }
            }
            Divider().frame(height: 22).padding(.horizontal, 8)
            Image(systemName: floating ? "macwindow.on.rectangle" : "rectangle.split.2x1")
                .font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            Text("\(count)").font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit().padding(.trailing, 10)
        }.padding(9).sagradaGlass(in: Capsule())
            .animation(reduceMotion ? nil : .spring(response: 0.27, dampingFraction: 0.84), value: selected)
            .accessibilityElement(children: .ignore).accessibilityLabel("Workspace \(selected), \(floating ? "Floating" : "Tiling"), \(count) windows")
    }
}
