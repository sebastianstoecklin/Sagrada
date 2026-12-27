import AppKit
import SwiftUI

extension View {
    func sagradaGlass<S: Shape>(in shape: S) -> some View {
        modifier(SagradaGlass(shape: shape))
    }

    func hudSurface() -> some View {
        fontDesign(.rounded)
            .sagradaGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .sagradaLocale()
    }
}

private struct SagradaGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if opaque {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.stroke(.primary.opacity(0.25), lineWidth: 1).allowsHitTesting(false))
        } else if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.primary.opacity(contrast == .increased ? 0.4 : 0.14), lineWidth: 1).allowsHitTesting(false))
        }
    }
}

struct HUDIcon: View {
    let symbol: String
    var tint: Color = .accentColor
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .symbolRenderingMode(.hierarchical).foregroundStyle(tint)
            .frame(width: 34, height: 34).background(tint.opacity(0.13), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Passive overlays never take keyboard focus. The shortcut search is a separate
/// key-capable panel, but uses the same SwiftUI surface and window backing.
open class NSPanelHud: NSPanel {
    private var dismissal: Task<Void, Never>?
    private var fadingOut = false

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        Self.configureGlassWindow(self)
    }

    static func configureGlassWindow(_ panel: NSPanel) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
    }

    func present(at frame: CGRect, interactive: Bool = false, for duration: TimeInterval? = nil, onDismiss: (() -> Void)? = nil) {
        dismissal?.cancel()
        dismissal = nil
        ignoresMouseEvents = !interactive
        if self.frame != frame.integral { setFrame(frame.integral, display: true) }
        if !isVisible || fadingOut {
            fadingOut = false
            if !isVisible {
                alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0
                orderFrontRegardless()
            }
            fade(to: 1)
        }
        guard let duration else { return }
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            fadingOut = true
            fade(to: 0)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            }
            if !Task.isCancelled {
                dismissHUD()
                onDismiss?()
            }
        }
    }

    func dismissHUD() {
        dismissal?.cancel()
        dismissal = nil
        fadingOut = false
        if isVisible { orderOut(nil) }
    }

    private func fade(to opacity: CGFloat) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { alphaValue = opacity; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            animator().alphaValue = opacity
        }
    }
}
