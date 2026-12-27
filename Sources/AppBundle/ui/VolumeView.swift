import AppKit
import SwiftUI

public final class VolumePanel: NSPanelHud {
    @MainActor public static let shared = VolumePanel()
    private lazy var host = NSHostingView(rootView: VolumeView(volume: 0))

    public func update(with volume: Float) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        if contentView !== host { contentView = host }
        host.rootView = VolumeView(volume: volume)
        let size = host.fittingSize
        present(at: CGRect(x: screen.maxX - size.width - 24, y: screen.midY - size.height / 2,
                           width: size.width, height: size.height), for: 2)
    }
}

struct VolumeView: View {
    let volume: Float
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var level: CGFloat { volume.isFinite ? CGFloat(min(1, max(0, volume))) : 0 }
    private var percentage: String { Double(level).formatted(.percent.precision(.fractionLength(0))) }
    private var speakerImage: String {
        switch level {
            case ..<0.01: "speaker.slash.fill"
            case ..<0.33: "speaker.wave.1.fill"
            case ..<0.66: "speaker.wave.2.fill"
            default: "speaker.wave.3.fill"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(percentage)
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            ZStack(alignment: .bottom) {
                Capsule().fill(.primary.opacity(0.12))
                Rectangle().fill(Color.accentColor.gradient).frame(height: 116 * level)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: level)
            }.frame(width: 14, height: 116).clipShape(Capsule())
            HUDIcon(symbol: speakerImage, tint: level == 0 ? .secondary : .accentColor)
        }.frame(width: 62).padding(.vertical, 12).hudSurface()
            .accessibilityElement(children: .ignore).accessibilityLabel("Volume")
            .accessibilityValue(Text(percentage))
    }
}
