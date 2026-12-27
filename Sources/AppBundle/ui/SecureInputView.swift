import AppKit
import Carbon
import SwiftUI

public final class SecureInputPanel: NSPanelHud {
    @MainActor public static let shared = SecureInputPanel()
    private var host: NSHostingView<SecureInputView>?

    public func refresh() {
        guard let activeMode, TrayMenuModel.shared.isEnabled,
              config.modes[activeMode]?.bindings.isEmpty == false, IsSecureEventInputEnabled() else {
            if isVisible { dismissHUD() }
            return
        }
        if !isVisible { updateFrame(isMinimized: true) }
    }

    public func updateFrame(isMinimized: Bool) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        let content = SecureInputView(isMinimized: isMinimized) { [weak self] in
            self?.updateFrame(isMinimized: !isMinimized)
        }
        let view = host ?? NSHostingView(rootView: content)
        if host == nil { host = view; contentView = view }
        view.rootView = content
        let size = view.fittingSize
        present(at: CGRect(x: screen.maxX - size.width - 24, y: screen.minY + 24,
                           width: size.width, height: size.height), interactive: true)
    }
}

struct SecureInputView: View {
    let isMinimized: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                HUDIcon(symbol: "lock.shield.fill", tint: .orange)
                if !isMinimized {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Secure Input").font(.headline)
                        Text("macOS blocks Sagrada shortcuts while Secure Input is active.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.frame(width: 275, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
            }.padding(isMinimized ? 9 : 14).contentShape(Rectangle())
        }.buttonStyle(.plain).hudSurface().accessibilityLabel("Secure Input")
            .accessibilityHint("macOS blocks Sagrada shortcuts while Secure Input is active.")
    }
}
