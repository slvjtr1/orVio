import SwiftUI

struct DetailView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    let item: CatalogItem
    var onPlay: (PlaybackRequest) -> Void

    @State private var meta: MetaDetail?
    @State private var relatedItems: [CatalogItem] = []
    @State private var selectedSeason: Int = 1
    @State private var isLoading = true
    @State private var isPickingBest = false
    @State private var bestStatusText: String?
    @State private var errorMessage: String?
    @State private var activeSourceTarget: SourceTarget?

    struct SourceTarget: Identifiable {
        let id = UUID()
        let videoId: String
        let episodeTitle: String?
        let previousEpisode: VideoEpisode?
        let nextEpisode: VideoEpisode?
    }

    private var savedEntry: LibraryEntry? {
        store.entry(for: item.id, type: item.type)
    }

    private var displayTitle: String { meta?.name ?? item.name }
    private var displayBackdrop: String? { meta?.background ?? item.background ?? meta?.poster ?? item.poster }
    private var displayPoster: String? { meta?.poster ?? item.poster }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                // Constrained responsive hero — Color.clear prevents scaledToFill from overflowing screen width
                Color.clear
                    .frame(height: 290)
                    .overlay {
                        OrVioRemoteImage(urlString: displayBackdrop, maxPixelSize: 1080) {
                            LinearGradient(
                                colors: [OrVioPalette.deepBurgundy, OrVioPalette.background],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
                    .overlay {
                        LinearGradient(
                            colors: [.clear, OrVioPalette.background.opacity(0.55), OrVioPalette.background],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .overlay(alignment: .bottomLeading) {
                        HStack(alignment: .bottom, spacing: 14) {
                            Color.clear
                                .frame(width: 96, height: 144)
                                .overlay {
                                    OrVioRemoteImage(urlString: displayPoster, maxPixelSize: 320) {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(OrVioPalette.surface)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                                )
                                .shadow(color: .black.opacity(0.6), radius: 12, y: 6)

                            VStack(alignment: .leading, spacing: 6) {
                                Text(displayTitle)
                                    .font(.title2.weight(.heavy))
                                    .foregroundStyle(OrVioPalette.primaryText)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)

                                HStack(spacing: 6) {
                                    if let y = meta?.releaseInfo ?? item.releaseInfo, !y.isEmpty { Text(y) }
                                    if let rt = meta?.runtime ?? item.runtime, !rt.isEmpty { Text("· \(rt)") }
                                    if let rating = meta?.imdbRating ?? item.imdbRating, !rating.isEmpty { Text("· ★ \(rating)") }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OrVioPalette.secondaryText)
                                .lineLimit(1)

                                if let genres = meta?.genres ?? item.genres, !genres.isEmpty {
                                    Text(genres.prefix(3).joined(separator: " • "))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(OrVioPalette.secondaryText)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, OrVioSpacing.screen)
                        .padding(.bottom, 12)
                    }
                    .clipped()

                // Primary & secondary actions (1-Tap Play Best + Sources + Library + Taste!)
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Button {
                            if store.autoPlayBestStream {
                                Task { await playBestOrOpenSources() }
                            } else {
                                openPrimaryPlay()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if isPickingBest {
                                    ProgressView().tint(theme.preset.onAccent).scaleEffect(0.85)
                                    Text(bestStatusText ?? "Finding best stream…")
                                        .font(.subheadline.weight(.bold))
                                        .lineLimit(1)
                                } else {
                                    Image(systemName: "play.fill")
                                    Text(
                                        savedEntry?.isInProgress == true
                                            ? (savedEntry?.lastVideoTitle.map { "Resume \($0)" } ?? "Resume")
                                            : (store.autoPlayBestStream ? "Play Best" : "Find Streams")
                                    )
                                    .font(.headline.weight(.bold))
                                    .lineLimit(1)
                                }
                            }
                            .foregroundStyle(theme.preset.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(theme.accentGradient)
                            .clipShape(Capsule())
                            .shadow(color: theme.preset.accent.opacity(0.45), radius: 14, y: 6)
                        }
                        .buttonStyle(.plain)
                        .disabled(isPickingBest)

                        if store.autoPlayBestStream {
                            Button {
                                openPrimaryPlay()
                            } label: {
                                Image(systemName: "list.bullet")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(OrVioPalette.primaryText)
                                    .frame(width: 50, height: 50)
                                    .background(OrVioPalette.surface)
                                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.75))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Browse all stream sources")
                        }
                    }

                    HStack(spacing: 8) {
                        actionPill(
                            title: savedEntry?.inWatchlist == true ? "Saved" : "Watchlist",
                            icon: savedEntry?.inWatchlist == true ? "bookmark.fill" : "bookmark",
                            active: savedEntry?.inWatchlist == true
                        ) {
                            store.toggleWatchlist(meta?.toCatalogItem() ?? item)
                        }

                        actionPill(
                            title: savedEntry?.isFavorite == true ? "Liked" : "Favorite",
                            icon: savedEntry?.isFavorite == true ? "heart.fill" : "heart",
                            active: savedEntry?.isFavorite == true
                        ) {
                            store.toggleFavorite(meta?.toCatalogItem() ?? item)
                        }

                        actionPill(
                            title: savedEntry?.isWatched == true ? "Watched" : "Seen",
                            icon: savedEntry?.isWatched == true ? "checkmark.circle.fill" : "checkmark.circle",
                            active: savedEntry?.isWatched == true
                        ) {
                            store.toggleWatched(meta?.toCatalogItem() ?? item)
                        }

                        let mark = store.tasteMark(for: item.id, type: item.type)
                        Menu {
                            ForEach([TasteMark.love, .like, .notForMe, .none]) { m in
                                Button {
                                    store.setTasteMark(m, for: meta?.toCatalogItem() ?? item)
                                } label: {
                                    Label(m == .none ? "Clear Rating" : m.label, systemImage: m.icon)
                                }
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: mark.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                Text(mark.label)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(mark != .none ? theme.preset.accent.opacity(0.32) : OrVioPalette.surface)
                            .foregroundStyle(mark != .none ? theme.preset.highlight : OrVioPalette.primaryText)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(mark != .none ? theme.preset.highlight.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.75)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, OrVioSpacing.screen)

                if let desc = meta?.description ?? item.description, !desc.isEmpty {
                    Text(desc)
                        .font(.subheadline)
                        .foregroundStyle(OrVioPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, OrVioSpacing.screen)
                }

                // Credits metadata
                if let directors = meta?.director, !directors.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Director")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(OrVioPalette.primaryText)
                        Text(directors.joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(OrVioPalette.secondaryText)
                    }
                    .padding(.horizontal, OrVioSpacing.screen)
                }

                if let cast = meta?.cast, !cast.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cast")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(OrVioPalette.primaryText)
                        Text(cast.prefix(10).joined(separator: ", "))
                            .font(.footnote)
                            .foregroundStyle(OrVioPalette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, OrVioSpacing.screen)
                }

                // Seasons & Episodes with per-episode watched toggles
                if item.type == "series" || item.type == "anime", let meta, !meta.sortedSeasons.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(meta.sortedSeasons, id: \.self) { season in
                                    Button {
                                        selectedSeason = season
                                    } label: {
                                        Text(season == 0 ? "Specials" : "Season \(season)")
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 15)
                                            .padding(.vertical, 8)
                                            .background(selectedSeason == season ? theme.preset.accent : OrVioPalette.surface)
                                            .foregroundStyle(selectedSeason == season ? theme.preset.onAccent : OrVioPalette.secondaryText)
                                            .overlay(
                                                Capsule().stroke(Color.white.opacity(selectedSeason == season ? 0.25 : 0.08), lineWidth: 0.75)
                                            )
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, OrVioSpacing.screen)
                        }

                        let eps = meta.episodes(for: selectedSeason)
                        let watchedCount = eps.filter { store.isEpisodeWatched(itemId: item.id, type: item.type, episodeId: $0.id) }.count

                        HStack {
                            Text("\(eps.count) Episodes")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(OrVioPalette.secondaryText)
                            if watchedCount > 0 {
                                Text("· \(watchedCount) watched")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.preset.highlight)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, OrVioSpacing.screen)

                        LazyVStack(spacing: 8) {
                            ForEach(Array(eps.enumerated()), id: \.element.id) { idx, ep in
                                let prevEp = idx > 0 ? eps[idx - 1] : nil
                                let nextEp = idx + 1 < eps.count ? eps[idx + 1] : nil
                                let epWatched = store.isEpisodeWatched(itemId: item.id, type: item.type, episodeId: ep.id)
                                let isLastPlayed = savedEntry?.lastVideoId == ep.id

                                HStack(spacing: 12) {
                                    Button {
                                        activeSourceTarget = SourceTarget(
                                            videoId: ep.id,
                                            episodeTitle: ep.displayTitle,
                                            previousEpisode: prevEp,
                                            nextEpisode: nextEp
                                        )
                                    } label: {
                                        HStack(spacing: 12) {
                                            Color.clear
                                                .frame(width: 112, height: 64)
                                                .overlay {
                                                    OrVioRemoteImage(urlString: ep.thumbnail ?? displayBackdrop, maxPixelSize: 280) {
                                                        RoundedRectangle(cornerRadius: 8).fill(OrVioPalette.secondarySurface)
                                                    }
                                                }
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                .overlay(alignment: .bottomLeading) {
                                                    if isLastPlayed && (savedEntry?.progressFraction ?? 0) > 0.02 {
                                                        GeometryReader { geo in
                                                            ZStack(alignment: .leading) {
                                                                Rectangle().fill(Color.black.opacity(0.6))
                                                                Rectangle().fill(theme.preset.highlight)
                                                                    .frame(width: geo.size.width * min(savedEntry?.progressFraction ?? 0, 1))
                                                            }
                                                        }
                                                        .frame(height: 3.5)
                                                    }
                                                }

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(ep.displayTitle)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(epWatched ? OrVioPalette.secondaryText : OrVioPalette.primaryText)
                                                    .lineLimit(1)
                                                if let overview = ep.overview, !overview.isEmpty {
                                                    Text(overview)
                                                        .font(.caption)
                                                        .foregroundStyle(OrVioPalette.secondaryText)
                                                        .lineLimit(2)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        store.toggleEpisodeWatched(item: meta.toCatalogItem(), episodeId: ep.id)
                                    } label: {
                                        Image(systemName: epWatched ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(epWatched ? theme.preset.highlight : OrVioPalette.secondaryText.opacity(0.7))
                                            .frame(width: 34, height: 34)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(epWatched ? "Mark episode unwatched" : "Mark episode watched")
                                }
                                .padding(10)
                                .background(isLastPlayed ? OrVioPalette.secondarySurface : OrVioPalette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(isLastPlayed ? theme.preset.highlight.opacity(0.35) : Color.white.opacity(0.06), lineWidth: 0.7)
                                )
                            }
                        }
                        .padding(.horizontal, OrVioSpacing.screen)
                    }
                } else if isLoading {
                    OrVioLoadingState(message: "Loading details…", accent: theme.preset.highlight)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(OrVioPalette.secondaryText)
                        .padding(.horizontal, OrVioSpacing.screen)
                }

                // Related content (same primary genre from real catalog add-on)
                if !relatedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        OrVioSectionHeader(
                            title: "More Like This",
                            subtitle: meta?.genres?.first,
                            accent: theme.preset.highlight
                        )
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(relatedItems) { rel in
                                    NavigationLink(value: rel) {
                                        OrVioPosterCard(
                                            title: rel.name,
                                            subtitle: store.contentPrefs.showCardYear ? rel.yearText : nil,
                                            imageURL: rel.poster,
                                            typeLabel: store.contentPrefs.showCardType ? rel.type : nil,
                                            width: store.contentPrefs.compactCards ? 98 : 114,
                                            height: store.contentPrefs.compactCards ? 147 : 171,
                                            accent: theme.preset.highlight
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, OrVioSpacing.screen)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, OrVioSpacing.dockClearance)
        }
        .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSourceTarget) { target in
            SourcesSheet(
                item: meta?.toCatalogItem() ?? item,
                videoId: target.videoId,
                episodeTitle: target.episodeTitle,
                previousEpisode: target.previousEpisode,
                nextEpisode: target.nextEpisode,
                resumeSec: (savedEntry?.lastVideoId == target.videoId && store.autoResume) ? (savedEntry?.timeOffsetSec ?? 0) : 0,
                onPlay: { req in
                    activeSourceTarget = nil
                    onPlay(req)
                }
            )
            .environment(store)
            .environment(theme)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .task { await loadMeta() }
    }

    private func actionPill(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(active ? theme.preset.accent.opacity(0.32) : OrVioPalette.surface)
            .foregroundStyle(active ? theme.preset.highlight : OrVioPalette.primaryText)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(active ? theme.preset.highlight.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.75)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func resolvedPrimaryTarget() -> SourceTarget {
        if item.type == "series" || item.type == "anime" {
            if let lastVid = savedEntry?.lastVideoId, !lastVid.isEmpty {
                var prevEp: VideoEpisode?
                var nextEp: VideoEpisode?
                if let videos = meta?.videos {
                    let sorted = videos.sorted {
                        if ($0.season ?? 0) != ($1.season ?? 0) { return ($0.season ?? 0) < ($1.season ?? 0) }
                        return ($0.episode ?? 0) < ($1.episode ?? 0)
                    }
                    if let idx = sorted.firstIndex(where: { $0.id == lastVid }) {
                        prevEp = idx > 0 ? sorted[idx - 1] : nil
                        nextEp = idx + 1 < sorted.count ? sorted[idx + 1] : nil
                    }
                }
                return SourceTarget(videoId: lastVid, episodeTitle: savedEntry?.lastVideoTitle, previousEpisode: prevEp, nextEpisode: nextEp)
            }
            if let firstSeason = meta?.sortedSeasons.first(where: { $0 >= 1 }) ?? meta?.sortedSeasons.first,
               let eps = meta?.episodes(for: firstSeason),
               let firstEp = eps.first {
                return SourceTarget(videoId: firstEp.id, episodeTitle: firstEp.displayTitle, previousEpisode: nil, nextEpisode: eps.count > 1 ? eps[1] : nil)
            }
        }
        return SourceTarget(videoId: item.id, episodeTitle: nil, previousEpisode: nil, nextEpisode: nil)
    }

    private func openPrimaryPlay() {
        activeSourceTarget = resolvedPrimaryTarget()
    }

    private func playBestOrOpenSources() async {
        let target = resolvedPrimaryTarget()
        let resume = (savedEntry?.lastVideoId == target.videoId && store.autoResume) ? (savedEntry?.timeOffsetSec ?? 0) : 0

        // Play local offline download immediately if present!
        if let offline = DownloadManager.shared.completedDownload(for: target.videoId) {
            let localURL = DownloadManager.shared.localFileURL(for: offline)
            onPlay(PlaybackRequest(
                item: meta?.toCatalogItem() ?? item,
                videoId: target.videoId,
                episodeTitle: target.episodeTitle,
                streamURL: localURL,
                startAtSec: resume,
                previousEpisode: target.previousEpisode,
                nextEpisode: target.nextEpisode,
                subtitles: [],
                qualityHint: offline.qualityHint
            ))
            return
        }

        isPickingBest = true
        bestStatusText = "Choosing best stream…"
        async let st = AddonClient.shared.fetchStreams(addons: store.enabledAddons, type: item.type, videoId: target.videoId)
        async let sb = AddonClient.shared.fetchSubtitles(addons: store.enabledAddons, type: item.type, videoId: target.videoId)
        let (streams, subs) = await (st, sb)
        isPickingBest = false
        bestStatusText = nil

        if let best = SmartStreamPicker.shared.pickBest(
            streams: streams,
            preferredAudioLang: store.titlePref(for: item.id)?.audioLanguage ?? store.preferredAudioLanguage,
            qualityCap: store.preferredQualityCap,
            hdrPref: store.hdrPreference
        ),
           let raw = best.stream.url,
           let url = URL(string: raw),
           store.preferredExternalPlayer == .none {
            onPlay(PlaybackRequest(
                item: meta?.toCatalogItem() ?? item,
                videoId: target.videoId,
                episodeTitle: target.episodeTitle,
                streamURL: url,
                startAtSec: resume,
                previousEpisode: target.previousEpisode,
                nextEpisode: target.nextEpisode,
                subtitles: subs,
                qualityHint: best.stream.resolutionBadge ?? best.stream.codecBadge,
                codecHint: best.stream.codecBadge,
                audioHint: best.stream.audioCodecBadge,
                containerHint: best.stream.containerBadge,
                hdrHint: best.stream.hdrBadge
            ))
        } else {
            activeSourceTarget = target
        }
    }

    private func loadMeta() async {
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await AddonClient.shared.fetchMeta(addons: store.enabledAddons, type: item.type, id: item.id)
            meta = loaded
            if let first = loaded.sortedSeasons.first(where: { $0 >= 1 }) ?? loaded.sortedSeasons.first {
                selectedSeason = first
            }
            // Fetch real same-genre related titles without blocking initial details display
            if let firstGenre = loaded.genres?.first, !firstGenre.isEmpty {
                let catalogAddon = store.enabledAddons.first {
                    ($0.manifest.catalogs?.contains(where: { $0.type == item.type }) ?? false)
                } ?? .defaultCinemeta
                if let fetched = try? await AddonClient.shared.fetchCatalog(
                    addon: catalogAddon,
                    type: item.type,
                    catalogId: "top",
                    genre: firstGenre
                ) {
                    relatedItems = Array(fetched.filter { $0.id != item.id }.prefix(12))
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
