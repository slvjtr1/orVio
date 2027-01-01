import SwiftUI

/// High-precision drag-to-seek timeline with buffered progress and neutral `--:--` duration placeholder.
struct PlayerTimelineView: View {
    let currentTime: Double
    let duration: Double?
    let bufferedTime: Double?
    let isScrubbing: Bool
    let accentColor: Color
    let highlightColor: Color
    let onBeginScrub: () -> Void
    let onChangeScrub: (Double) -> Void
    let onEndScrub: (Double) -> Void

    private var hasKnownDuration: Bool {
        if let duration, duration.isFinite, duration > 0.5 { return true }
        return false
    }

    private var progressFraction: Double {
        guard let duration, hasKnownDuration else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    private var bufferedFraction: Double? {
        guard let duration, hasKnownDuration, let bufferedTime, bufferedTime > 0 else { return nil }
        return min(max(bufferedTime / duration, 0), 1)
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(hasKnownDuration || currentTime > 0 ? Self.formatTime(currentTime) : "--:--")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white.opacity(0.94))
                .frame(minWidth: 46, alignment: .leading)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let trackHeight: CGFloat = isScrubbing ? 6 : 4
                let knobSize: CGFloat = isScrubbing ? 18 : 13

                ZStack(alignment: .leading) {
                    // Base track
                    Capsule()
                        .fill(Color.white.opacity(0.24))
                        .frame(height: trackHeight)

                    // Real buffered range (only shown when reported by engine)
                    if let buf = bufferedFraction {
                        Capsule()
                            .fill(Color.white.opacity(0.42))
                            .frame(width: width * buf, height: trackHeight)
                    }

                    // Elapsed crimson gradient fill
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [accentColor, highlightColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: width * progressFraction, height: trackHeight)

                    // Interactive thumb
                    if hasKnownDuration {
                        Circle()
                            .fill(Color.white)
                            .frame(width: knobSize, height: knobSize)
                            .shadow(color: accentColor.opacity(0.6), radius: isScrubbing ? 8 : 3)
                            .offset(x: max(0, min(width - knobSize, width * progressFraction - knobSize / 2)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard let duration, hasKnownDuration else { return }
                            if !isScrubbing { onBeginScrub() }
                            let fraction = min(max(value.location.x / width, 0), 1)
                            onChangeScrub(Double(fraction) * duration)
                        }
                        .onEnded { value in
                            guard let duration, hasKnownDuration else { return }
                            let fraction = min(max(value.location.x / width, 0), 1)
                            onEndScrub(Double(fraction) * duration)
                        }
                )
                .animation(.easeOut(duration: 0.14), value: isScrubbing)
            }
            .frame(height: 36)
            .opacity(hasKnownDuration ? 1.0 : 0.55)
            .allowsHitTesting(hasKnownDuration)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(hasKnownDuration ? "\(Self.formatTime(currentTime)) of \(Self.formatTime(duration ?? 0))" : "Loading duration")

            Text(hasKnownDuration ? Self.formatTime(duration ?? 0) : "--:--")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white.opacity(0.86))
                .frame(minWidth: 46, alignment: .trailing)
        }
    }

    static func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "--:--" }
        let total = Int(sec)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
