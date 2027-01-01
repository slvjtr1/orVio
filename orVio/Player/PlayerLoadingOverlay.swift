import SwiftUI

/// Premium cinematic loading experience for orVio Beta 1.1.0:
/// - Immediately renders actual content backdrop/poster under a deep obsidian-burgundy scrim.
/// - Displays title, episode/year info, real contextual stage label, custom burgundy/crimson arc loader,
///   and secondary playback engine chip.
/// - Branded V-emblem fallback when artwork is unavailable (never a bare black screen!).
/// - Strictly non-interactive (`allowsHitTesting(false)`) so the Back button above always stays tappable.
struct PlayerLoadingOverlay: View {
    let item: CatalogItem
    let episodeTitle: String?
    let state: PlayerState
    let engineKind: PlayerEngineKind
    let theme: OrVioThemeManager

    @State private var spinAngle: Double = 0

    private var artworkURL: String? {
        item.background ?? item.poster
    }

    var body: some View {
        ZStack {
            // Layer 1: Branded obsidian-burgundy fallback background
            LinearGradient(
                colors: [
                    Color(hex: 0x050506),
                    theme.preset.deep.opacity(0.9),
                    Color(hex: 0x0A0608)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            // Layer 2: Real backdrop/poster artwork constrained cleanly
            if let url = artworkURL, !url.isEmpty {
                GeometryReader { geo in
                    OrVioRemoteImage(urlString: url, maxPixelSize: 1280) {
                        brandedFallbackGlow
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .ignoresSafeArea()
            } else {
                brandedFallbackGlow
            }

            // Layer 3: Cinematic vignette & burgundy atmospheric scrim
            ZStack {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.68),
                        Color.black.opacity(0.45),
                        theme.preset.deep.opacity(0.62),
                        Color.black.opacity(0.88)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [theme.preset.accent.opacity(0.18), .clear],
                    center: .center,
                    startRadius: 20,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()

            // Layer 4: Centered content identity + custom loader + real stage status
            VStack(spacing: 18) {
                OrVioArcLoader(
                    deepColor: theme.preset.deep,
                    accentColor: theme.preset.accent,
                    highlightColor: theme.preset.highlight,
                    angle: spinAngle
                )
                .frame(width: 58, height: 58)

                VStack(spacing: 6) {
                    Text(item.name)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(OrVioPalette.primaryText)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if let episodeTitle, !episodeTitle.isEmpty {
                        Text(episodeTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.preset.highlight)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                    } else if let year = item.yearText {
                        Text(year)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(OrVioPalette.secondaryText)
                    }
                }
                .padding(.horizontal, 28)

                VStack(spacing: 4) {
                    Text(state.statusLabel)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(OrVioPalette.primaryText)
                    if !state.statusSubtitle.isEmpty {
                        Text(state.statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(OrVioPalette.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 32)

                Text(engineKind.rawValue)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.45))
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                    .clipShape(Capsule())
                    .padding(.top, 2)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
                spinAngle = 360
            }
        }
    }

    private var brandedFallbackGlow: some View {
        ZStack {
            RadialGradient(
                colors: [theme.preset.accent.opacity(0.28), .clear],
                center: .center,
                startRadius: 10,
                endRadius: 320
            )
            Image("OrVioEmblem")
                .resizable()
                .scaledToFit()
                .frame(width: 140, height: 140)
                .opacity(0.16)
        }
        .ignoresSafeArea()
    }
}

/// Lightweight custom burgundy-to-crimson loading ring (zero interference with video decoding).
struct OrVioArcLoader: View {
    let deepColor: Color
    let accentColor: Color
    let highlightColor: Color
    var angle: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 3.5)

            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(
                    AngularGradient(
                        colors: [deepColor.opacity(0.2), accentColor, highlightColor],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 3.8, lineCap: .round)
                )
                .rotationEffect(.degrees(angle))
        }
    }
}
