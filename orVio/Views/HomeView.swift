import SwiftUI

struct HomeView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    var onPlay: (PlaybackRequest) -> Void
    var onOpenSearch: () -> Void
    var onScrollDelta: (CGFloat) -> Void = { _ in }

    @State private var trendingMovies: [CatalogItem] = []
    @State private var popularSeries: [CatalogItem] = []
    @State private var animeItems: [CatalogItem] = []
    @State private var newMovies: [CatalogItem] = []
    @State private var newSeries: [CatalogItem] = []
    @State private var actionMovies: [CatalogItem] = []
    @State private var sciFiMovies: [CatalogItem] = []
    @State private var dramaSeries: [CatalogItem] = []
    @State private var horrorMovies: [CatalogItem] = []
    @State private var comedyMovies: [CatalogItem] = []
    @State private var activeAddonId: String = InstalledAddon.defaultCinemeta.manifest.id
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var heroItems: [CatalogItem] {
        var seen = Set<String>()
        var combined: [CatalogItem] = []
        for item in (trendingMovies.prefix(3) + popularSeries.prefix(2)) {
            if seen.insert(item.uniqueKey).inserted {
                combined.append(item)
            }
        }
        return Array(combined.prefix(5))
    }

    private var cardSize: (CGFloat, CGFloat) {
        store.contentPrefs.compactCards ? (102, 153) : (122, 183)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: OrVioSpacing.xl) {
                    OrVioHeader(
                        title: "orVio",
                        showEmblem: true,
                        trailingAction: onOpenSearch,
                        trailingIcon: "magnifyingglass",
                        trailingLabel: "Search and Discover"
                    )

                    if !heroItems.isEmpty {
                        OrVioHeroCarousel(items: heroItems, theme: theme) { item in
                            if let saved = store.entry(for: item.id, type: item.type), saved.isInProgress {
                                return saved.lastVideoTitle.map { "Resume \($0)" } ?? "Resume"
                            }
                            return "Play"
                        }
                    } else if isLoading {
                        RoundedRectangle(cornerRadius: OrVioRadius.hero, style: .continuous)
                            .fill(OrVioPalette.surface)
                            .frame(height: 356)
                            .padding(.horizontal, OrVioSpacing.screen)
                            .redacted(reason: .placeholder)
                    }

                    // Continue Watching (100% local + imported progress)
                    if !store.continueWatching.isEmpty {
                        localEntryRow(
                            title: "Continue Watching",
                            subtitle: "Pick up where you left off",
                            entries: store.continueWatching,
                            showProgress: true
                        )
                    }

                    if let errorMessage, trendingMovies.isEmpty && popularSeries.isEmpty {
                        OrVioEmptyState(
                            title: "Unable to Load Catalogs",
                            message: errorMessage,
                            icon: "wifi.exclamationmark",
                            actionTitle: "Retry",
                            accent: theme.preset.highlight
                        ) {
                            Task { await loadCatalogs() }
                        }
                    }

                    // Primary catalog rows (only rendered when real data is available, or skeleton during initial load)
                    catalogOrSkeletonRow(
                        ref: CatalogReference(
                            title: "Trending Movies",
                            subtitle: "Most popular right now",
                            addonId: activeAddonId,
                            type: "movie",
                            catalogId: "top",
                            genre: nil
                        ),
                        items: trendingMovies
                    )

                    catalogOrSkeletonRow(
                        ref: CatalogReference(
                            title: "Popular Series",
                            subtitle: "Top television shows",
                            addonId: activeAddonId,
                            type: "series",
                            catalogId: "top",
                            genre: nil
                        ),
                        items: popularSeries
                    )

                    if store.contentPrefs.showAnimeRow && (!animeItems.isEmpty || isLoading) {
                        catalogOrSkeletonRow(
                            ref: CatalogReference(
                                title: "Anime & Animation",
                                subtitle: "Animated series",
                                addonId: activeAddonId,
                                type: "series",
                                catalogId: "top",
                                genre: "Animation"
                            ),
                            items: animeItems
                        )
                    }

                    if !newMovies.isEmpty {
                        OrVioContentRow(
                            ref: CatalogReference(
                                title: "New Movies",
                                subtitle: "Latest releases",
                                addonId: activeAddonId,
                                type: "movie",
                                catalogId: "year",
                                genre: nil
                            ),
                            items: newMovies,
                            store: store,
                            theme: theme,
                            onPlay: onPlay
                        )
                    }

                    if !newSeries.isEmpty {
                        OrVioContentRow(
                            ref: CatalogReference(
                                title: "New Series",
                                subtitle: "Recently premiered",
                                addonId: activeAddonId,
                                type: "series",
                                catalogId: "year",
                                genre: nil
                            ),
                            items: newSeries,
                            store: store,
                            theme: theme,
                            onPlay: onPlay
                        )
                    }

                    if store.contentPrefs.showGenreRows {
                        if !actionMovies.isEmpty {
                            OrVioContentRow(
                                ref: CatalogReference(
                                    title: "Action",
                                    addonId: activeAddonId,
                                    type: "movie",
                                    catalogId: "top",
                                    genre: "Action"
                                ),
                                items: actionMovies,
                                store: store,
                                theme: theme,
                                onPlay: onPlay
                            )
                        }

                        if !sciFiMovies.isEmpty {
                            OrVioContentRow(
                                ref: CatalogReference(
                                    title: "Science Fiction",
                                    addonId: activeAddonId,
                                    type: "movie",
                                    catalogId: "top",
                                    genre: "Sci-Fi"
                                ),
                                items: sciFiMovies,
                                store: store,
                                theme: theme,
                                onPlay: onPlay
                            )
                        }

                        if !dramaSeries.isEmpty {
                            OrVioContentRow(
                                ref: CatalogReference(
                                    title: "Drama Series",
                                    addonId: activeAddonId,
                                    type: "series",
                                    catalogId: "top",
                                    genre: "Drama"
                                ),
                                items: dramaSeries,
                                store: store,
                                theme: theme,
                                onPlay: onPlay
                            )
                        }

                        if !horrorMovies.isEmpty {
                            OrVioContentRow(
                                ref: CatalogReference(
                                    title: "Horror",
                                    addonId: activeAddonId,
                                    type: "movie",
                                    catalogId: "top",
                                    genre: "Horror"
                                ),
                                items: horrorMovies,
                                store: store,
                                theme: theme,
                                onPlay: onPlay
                            )
                        }

                        if !comedyMovies.isEmpty {
                            OrVioContentRow(
                                ref: CatalogReference(
                                    title: "Comedy",
                                    addonId: activeAddonId,
                                    type: "movie",
                                    catalogId: "top",
                                    genre: "Comedy"
                                ),
                                items: comedyMovies,
                                store: store,
                                theme: theme,
                                onPlay: onPlay
                            )
                        }
                    }

                    if store.contentPrefs.showRecentlyWatchedRow && !store.recentlyWatched.isEmpty {
                        localEntryRow(
                            title: "Recently Watched",
                            entries: Array(store.recentlyWatched.prefix(20)),
                            showProgress: true
                        )
                    }

                    if !store.favorites.isEmpty {
                        localEntryRow(
                            title: "My Favorites",
                            entries: store.favorites,
                            showProgress: false
                        )
                    }
                }
                .padding(.bottom, OrVioSpacing.dockClearance)
            }
            .dockScrollObserver(onScrollDelta)
            .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
            .navigationDestination(for: CatalogItem.self) { item in
                DetailView(item: item, onPlay: onPlay)
            }
            .refreshable { await loadCatalogs() }
            .task {
                if trendingMovies.isEmpty { await loadCatalogs() }
            }
        }
    }

    @ViewBuilder
    private func catalogOrSkeletonRow(ref: CatalogReference, items: [CatalogItem]) -> some View {
        if !items.isEmpty {
            OrVioContentRow(ref: ref, items: items, store: store, theme: theme, onPlay: onPlay)
        } else if isLoading {
            VStack(alignment: .leading, spacing: 10) {
                OrVioSectionHeader(title: ref.title, subtitle: ref.subtitle, accent: theme.preset.highlight)
                SkeletonPosterRow()
            }
        }
    }

    private func localEntryRow(title: String, subtitle: String? = nil, entries: [LibraryEntry], showProgress: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            OrVioSectionHeader(
                title: title,
                subtitle: subtitle,
                countBadge: entries.count,
                accent: theme.preset.highlight
            )

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(entries) { entry in
                        let sub: String? = {
                            if showProgress, let last = entry.lastVideoTitle, !last.isEmpty { return last }
                            if showProgress && entry.progressFraction > 0.01 { return "\(Int(entry.progressFraction * 100))% watched" }
                            return store.contentPrefs.showCardYear ? entry.releaseInfo : nil
                        }()

                        NavigationLink(value: CatalogItem(
                            id: entry.id,
                            type: entry.type,
                            name: entry.name,
                            poster: entry.poster,
                            background: entry.background,
                            releaseInfo: entry.releaseInfo
                        )) {
                            OrVioPosterCard(
                                title: entry.name,
                                subtitle: sub,
                                imageURL: entry.poster,
                                typeLabel: store.contentPrefs.showCardType ? entry.type : nil,
                                isWatched: store.contentPrefs.showCardWatchedBadge && entry.isWatched,
                                progress: (showProgress && entry.progressFraction > 0.01) ? entry.progressFraction : nil,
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

    private func loadCatalogs() async {
        isLoading = true
        errorMessage = nil

        let catalogAddon = store.enabledAddons.first {
            ($0.manifest.catalogs?.contains(where: { $0.type == "movie" }) ?? false)
        } ?? .defaultCinemeta
        activeAddonId = catalogAddon.manifest.id

        async let moviesTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "top")
        async let seriesTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "series", catalogId: "top")
        async let newMoviesTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "year")
        async let newSeriesTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "series", catalogId: "year")
        async let animeTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "series", catalogId: "top", genre: "Animation")

        let (m, s, nm, ns, a) = await (moviesTask, seriesTask, newMoviesTask, newSeriesTask, animeTask)
        trendingMovies = Array((m ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        popularSeries = Array((s ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        newMovies = Array((nm ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        newSeries = Array((ns ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        animeItems = Array((a ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))

        if trendingMovies.isEmpty && popularSeries.isEmpty {
            errorMessage = "Check your internet connection or installed catalog add-ons."
        }
        isLoading = false

        // Load genre rows lazily so primary hero & top rows render faster
        guard store.contentPrefs.showGenreRows else { return }
        async let actTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "top", genre: "Action")
        async let sciTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "top", genre: "Sci-Fi")
        async let draTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "series", catalogId: "top", genre: "Drama")
        async let horTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "top", genre: "Horror")
        async let comTask = try? AddonClient.shared.fetchCatalog(addon: catalogAddon, type: "movie", catalogId: "top", genre: "Comedy")

        let (act, sci, dra, hor, com) = await (actTask, sciTask, draTask, horTask, comTask)
        actionMovies = Array((act ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        sciFiMovies = Array((sci ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        dramaSeries = Array((dra ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        horrorMovies = Array((hor ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
        comedyMovies = Array((com ?? []).filter { !store.isHiddenByTaste($0.id, type: $0.type) }.prefix(20))
    }
}
