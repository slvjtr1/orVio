import SwiftUI

// MARK: - OrVio Shared Design System Components

struct OrVioHeader: View {
    let title: String
    var showEmblem: Bool = true
    var trailingAction: (() -> Void)? = nil
    var trailingIcon: String = "magnifyingglass"
    var trailingLabel: String = "Search"

    var body: some View {
        HStack(spacing: 10) {
            if showEmblem {
                Image("OrVioEmblem")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.title2.weight(.heavy))
                .foregroundStyle(OrVioPalette.primaryText)
            Spacer()
            if let trailingAction {
                Button(action: trailingAction) {
                    Image(systemName: trailingIcon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(OrVioPalette.primaryText)
                        .frame(width: 38, height: 38)
                        .background(OrVioPalette.surface.opacity(0.92))
                        .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 0.75))
                        .clipShape(Circle())
                }
                .accessibilityLabel(trailingLabel)
            }
        }
        .padding(.horizontal, OrVioSpacing.screen)
        .padding(.top, OrVioSpacing.sm)
    }
}

struct OrVioSectionHeader<Destination: View>: View {
    let title: String
    var subtitle: String? = nil
    var countBadge: Int? = nil
    var seeAllDestination: (() -> Destination)? = nil
    var accent: Color = OrVioPalette.highlightCrimson

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(OrVioPalette.primaryText)
                    if let countBadge, countBadge > 0 {
                        Text("\(countBadge)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.18))
                            .clipShape(Capsule())
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(OrVioPalette.secondaryText)
                }
            }
            Spacer()
            if let seeAllDestination {
                NavigationLink(destination: seeAllDestination) {
                    HStack(spacing: 3) {
                        Text("See All")
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, OrVioSpacing.screen)
    }
}

extension OrVioSectionHeader where Destination == EmptyView {
    init(title: String, subtitle: String? = nil, countBadge: Int? = nil, accent: Color = OrVioPalette.highlightCrimson) {
        self.title = title
        self.subtitle = subtitle
        self.countBadge = countBadge
        self.seeAllDestination = nil
        self.accent = accent
    }
}

struct OrVioPrimaryButton: View {
    let title: String
    var icon: String? = nil
    var theme: OrVioThemeManager
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.subheadline.weight(.bold))
            .foregroundStyle(theme.preset.onAccent)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(theme.accentGradient)
            .clipShape(Capsule())
            .shadow(color: theme.preset.accent.opacity(0.42), radius: 12, y: 5)
        }
        .buttonStyle(.plain)
    }
}

struct OrVioSecondaryButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(OrVioPalette.primaryText)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.13))
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct OrVioEmptyState: View {
    let title: String
    let message: String
    let icon: String
    var actionTitle: String? = nil
    var accent: Color = OrVioPalette.highlightCrimson
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(accent.opacity(0.85))
            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(OrVioPalette.primaryText)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.footnote)
                .foregroundStyle(OrVioPalette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct OrVioLoadingState: View {
    var message: String = "Loading…"
    var accent: Color = OrVioPalette.highlightCrimson

    var body: some View {
        VStack(spacing: 10) {
            ProgressView().tint(accent)
            Text(message)
                .font(.caption)
                .foregroundStyle(OrVioPalette.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct OrVioPosterCard: View {
    let title: String
    var subtitle: String? = nil
    let imageURL: String?
    var typeLabel: String? = nil
    var isWatched: Bool = false
    var progress: Double? = nil
    var width: CGFloat = 122
    var height: CGFloat = 183
    var accent: Color = OrVioPalette.highlightCrimson

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.clear
                    .frame(width: width, height: height)
                    .overlay {
                        OrVioRemoteImage(urlString: imageURL, maxPixelSize: width * 2.4) {
                            RoundedRectangle(cornerRadius: OrVioRadius.card, style: .continuous)
                                .fill(OrVioPalette.surface)
                                .overlay {
                                    Image(systemName: "film")
                                        .font(.title3)
                                        .foregroundStyle(OrVioPalette.secondaryText.opacity(0.35))
                                }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: OrVioRadius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrVioRadius.card, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    )

                // Top badges (minimal, uncluttered)
                VStack {
                    HStack {
                        if let typeLabel, !typeLabel.isEmpty {
                            Text(typeLabel.uppercased())
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.65))
                                .clipShape(Capsule())
                        }
                        Spacer()
                        if isWatched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(accent)
                                .background(Circle().fill(Color.black.opacity(0.75)))
                        }
                    }
                    .padding(6)
                    Spacer()
                    if let progress, progress > 0.01 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.black.opacity(0.6))
                                Capsule().fill(accent).frame(width: geo.size.width * min(max(progress, 0), 1))
                            }
                        }
                        .frame(height: 4)
                        .padding(6)
                    }
                }
            }
            .frame(width: width, height: height)

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(OrVioPalette.primaryText)
                .lineLimit(1)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

struct OrVioHeroCarousel: View {
    let items: [CatalogItem]
    var theme: OrVioThemeManager
    var resumeLabelFor: (CatalogItem) -> String?

    @State private var currentIndex: Int = 0

    var body: some View {
        VStack(spacing: 10) {
            TabView(selection: $currentIndex) {
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.uniqueKey) { idx, item in
                    Color.clear
                        .frame(height: 356)
                        .overlay {
                            OrVioRemoteImage(urlString: item.background ?? item.poster, maxPixelSize: 1080) {
                                LinearGradient(
                                    colors: [OrVioPalette.deepBurgundy, OrVioPalette.surface],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            }
                        }
                        .overlay {
                            LinearGradient(
                                colors: [.clear, OrVioPalette.background.opacity(0.45), OrVioPalette.background.opacity(0.95)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .overlay(alignment: .bottomLeading) {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(item.name)
                                    .font(.title.weight(.heavy))
                                    .foregroundStyle(OrVioPalette.primaryText)
                                    .lineLimit(2)

                                HStack(spacing: 6) {
                                    if let y = item.yearText { Text(y) }
                                    if let g = item.genres?.first { Text("· \(g)") }
                                    if let rt = item.runtime, !rt.isEmpty { Text("· \(rt)") }
                                    if let rating = item.imdbRating, !rating.isEmpty { Text("· ★ \(rating)") }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OrVioPalette.secondaryText)

                                if let desc = item.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(.footnote)
                                        .foregroundStyle(OrVioPalette.secondaryText)
                                        .lineLimit(2)
                                }

                                HStack(spacing: 10) {
                                    NavigationLink(value: item) {
                                        Label(resumeLabelFor(item) ?? "Play", systemImage: "play.fill")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(theme.preset.onAccent)
                                            .padding(.horizontal, 22)
                                            .padding(.vertical, 11)
                                            .background(theme.accentGradient)
                                            .clipShape(Capsule())
                                            .shadow(color: theme.preset.accent.opacity(0.45), radius: 10, y: 4)
                                    }
                                    .buttonStyle(.plain)

                                    NavigationLink(value: item) {
                                        Label("Details", systemImage: "info.circle")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(OrVioPalette.primaryText)
                                            .padding(.horizontal, 18)
                                            .padding(.vertical, 11)
                                            .background(Color.white.opacity(0.14))
                                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.top, 2)
                            }
                            .padding(18)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: OrVioRadius.hero, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrVioRadius.hero, style: .continuous)
                                .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
                        )
                        .padding(.horizontal, OrVioSpacing.screen)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 360)

            if items.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<min(items.count, 5), id: \.self) { idx in
                        Capsule()
                            .fill(currentIndex == idx ? theme.preset.highlight : Color.white.opacity(0.24))
                            .frame(width: currentIndex == idx ? 18 : 6, height: 6)
                            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: currentIndex)
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }
}

struct OrVioContentRow: View {
    let ref: CatalogReference
    let items: [CatalogItem]
    let store: LocalStore
    let theme: OrVioThemeManager
    var onPlay: (PlaybackRequest) -> Void

    private var cardSize: (CGFloat, CGFloat) {
        store.contentPrefs.compactCards ? (102, 153) : (122, 183)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OrVioSectionHeader(
                title: ref.title,
                subtitle: ref.subtitle,
                seeAllDestination: {
                    CatalogBrowseView(reference: ref, initialItems: items, onPlay: onPlay)
                },
                accent: theme.preset.highlight
            )

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        let saved = store.entry(for: item.id, type: item.type)
                        NavigationLink(value: item) {
                            OrVioPosterCard(
                                title: item.name,
                                subtitle: store.contentPrefs.showCardYear ? item.yearText : nil,
                                imageURL: item.poster,
                                typeLabel: store.contentPrefs.showCardType ? item.type : nil,
                                isWatched: store.contentPrefs.showCardWatchedBadge && (saved?.isWatched ?? false),
                                progress: saved?.isInProgress == true && (saved?.progressFraction ?? 0) > 0.01 ? saved?.progressFraction : nil,
                                width: cardSize.0,
                                height: cardSize.1,
                                accent: theme.preset.highlight
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, OrVioSpacing.screen)
            }
        }
    }
}

struct OrVioSettingsSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        Section {
            content()
        } header: {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(OrVioPalette.secondaryText)
        } footer: {
            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption2)
                    .foregroundStyle(OrVioPalette.secondaryText.opacity(0.8))
            }
        }
    }
}
