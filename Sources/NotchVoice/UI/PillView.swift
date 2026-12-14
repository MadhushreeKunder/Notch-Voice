import SwiftUI

/// The pill that hangs out of the notch: waveform · live transcript · status · stop · menu.
struct PillView: View {
    let model: PillModel
    let notchHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Color.black.frame(height: notchHeight)  // blends into the notch
            HStack(spacing: 12) {
                Waveform(level: model.level, active: model.phase == .listening)
                    .frame(width: 22, height: 18)

                Text(caption)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)

                if !model.status.isEmpty {
                    Text(model.status)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.15), in: Capsule())
                        .lineLimit(1)
                        .transition(.opacity.combined(with: .scale))
                }

                Button(action: model.onStop) {
                    Image(systemName: "stop.fill").font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .help("Stop")

                Menu {
                    Button("Set Jev API key…", action: model.onSetKey)
                    Button("Open log", action: model.onOpenLog)
                    Divider()
                    Button("Quit NotchVoice", action: model.onQuit)
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(.white)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, 18)
            .frame(height: 46)
        }
        .background(Color.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22))
        .animation(.snappy(duration: 0.25), value: model.status)
    }

    private var caption: String {
        if !model.transcript.isEmpty { return model.transcript }
        return model.phase == .listening ? "Listening…" : " "
    }
}

private struct Waveform: View {
    let level: Float
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<4) { i in
                    let wobble = (sin(t * 9 + Double(i) * 1.3) + 1) / 2
                    let h = active ? 0.25 + 0.75 * CGFloat(level) * CGFloat(0.5 + wobble / 2) : 0.3
                    Capsule().fill(.white).frame(width: 3.5).scaleEffect(y: max(0.2, h), anchor: .center)
                }
            }
        }
    }
}
