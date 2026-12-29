import SwiftUI

struct DictationHUD: View {
    enum Content: Equatable {
        case recording(time: String, language: String, app: String, microphone: String, preview: String, level: Int, paused: Bool, skipped: Bool, continuous: Bool)
        case notice(String, recoverable: Bool)

        var interactive: Bool {
            switch self {
                case .recording(_, _, _, _, _, _, _, _, let continuous): continuous
                case .notice(_, let recoverable): recoverable
            }
        }
    }

    let content: Content
    let availableWidth: CGFloat
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            switch content {
                case let .recording(time, language, app, microphone, preview, level, paused, skipped, continuous):
                    HUDIcon(symbol: paused ? "pause.fill" : "mic.fill", tint: paused || skipped ? .orange : .red)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(time).monospacedDigit().fixedSize()
                            meter(level)
                            Text(language).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                            Text(app).truncationMode(.tail)
                        }.font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(verbatim: microphone).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(microphone)
                        Group {
                            if paused { Text("Paused").foregroundStyle(.secondary) }
                            else if skipped { Text("Listening — text skipped").foregroundStyle(.orange) }
                            else if preview.isEmpty { Text("Listening").foregroundStyle(.secondary) }
                            else { Text(verbatim: preview).truncationMode(.head) }
                        }.font(.body).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if continuous {
                        control(paused ? "Resume" : "Pause", icon: paused ? "play.fill" : "pause.fill")
                    }
                case let .notice(message, recoverable):
                    HUDIcon(symbol: recoverable ? "text.badge.plus" : "waveform")
                    Text(verbatim: message).font(.callout.weight(.medium)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    if recoverable { control("Insert draft", icon: "text.badge.plus") }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(width: recordingWidth, alignment: .leading)
        .frame(maxWidth: min(660, availableWidth))
        .hudSurface()
    }

    private var recordingWidth: CGFloat? {
        guard case .recording = content else { return nil }
        return min(content.interactive ? 560 : 460, availableWidth)
    }

    private func meter(_ level: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<8, id: \.self) { index in
                Capsule().fill(index < level ? Color.accentColor : Color.primary.opacity(0.15))
                    .frame(width: 3, height: CGFloat(5 + index))
            }
        }.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: level).accessibilityHidden(true)
    }

    private func control(_ title: LocalizedStringKey, icon: String) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.callout.weight(.semibold))
                .padding(.horizontal, 12).frame(height: 32)
                .background(.primary.opacity(0.09), in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize()
    }
}
