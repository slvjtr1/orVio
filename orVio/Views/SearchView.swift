import SwiftUI

/// Combined Discover + Search destination:
/// - Pinned search bar cleanly at the TOP (never covered by the floating Liquid Glass dock).
/// - Full Discover catalog browser with organized filter sheet (Genre, Period, Min Rating,
///   Sort Order, Watched Status, Catalog Provider) and incremental pagination.
struct SearchView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    @Binding var focusSearchTrigger: Bool
    var onPlay: (PlaybackRequest) -> Void
    var onScrollDelta: (CGFloat) -> Void = { _ in }

    enum Category: String, CaseIterable, Identifiable {
        case movies = "Movies"
        case series = "Series"
        case anime = "Anime"
        var id: String { rawValue }
    }

    enum ReleasePeriod: String, CaseIterable, Identifiable {
        case all = "Any Year"
        case d2020s = "2020s"
        case d2010s = "2010s"
        case d2000s = "2000s"
        case classic = "Before 2000"
        var id: String { rawValue }
    }

    enum WatchedFilter: String, CaseIterable, Identifiable {
        case all = "All Titles"
        case unwatched = "Unwatched"
        case watched = "Watched"
        case inLibrary = "In Library"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var searchResults: [CatalogItem] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    @State private var category: Category = .movies
    @State private var selectedGenre = "All"
    @State private var releasePeriod: ReleasePeriod = .all
    @State private var minRating: Double = 0
    @State private var sortOption: CatalogSortOption = .defaultOrder
    @State private var watchedFilter: WatchedFilter = .all
    @State private var selectedAddonId: String = ""

    @State private var showFilterSheet = false
    @State private var discoverItems: [CatalogItem] = []
    @State private var isLoadingDiscover = false
    @State private var discoverError: String?
    @State private var canLoadMore = true

    private let genres = [
        "All", "Action", "Adventure", "Animation", "Comedy", "Crime",
        "Documentary", "Drama", "Family", "Fantasy", "Horror",
        "Mystery", "Romance", "Sci-Fi", "Thriller"
    ]

    private var columns: [GridItem] {
        let minW: CGFloat = store.contentPrefs.compactCards ? 94 : 106
        return [GridItem(.adaptive(minimum: minW, maximum: 140), spacing: 12)]
    }

    private var cardSize: (CGFloat, CGFloat) {
        store.contentPrefs.compactCards ? (96, 144) : (112, 168)
    }

    private var isShowingSearch: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }

    private var activeType: String {
        category == .movies ? "movie" : "series"
    }

    private var availableCatalogAddons: [InstalledAddon] {
        let matching = store.enabledAddons.filter {
            $0.manifest.catalogs?.contains(where: { $0.type == activeType }) ?? false
        }
        return matching.isEmpty ? [.defaultCinemeta] : matching
    }

    private var activeFilterCount: Int {
        var count = 0
        if selectedGenre != "All" { count += 1 }
        if releasePeriod != .all { count += 1 }
        if minRating > 0 { count += 1 }
        if sortOption != .defaultOrder { count += 1 }
        if watchedFilter != .all { count += 1 }
        if !selectedAddonId.isEmpty { count += 1 }
        return count
    }

    private var filteredDiscoverItems: [CatalogItem] {
        applyFilters(to: discoverItems)
    }

    private var filteredSearchResults: [CatalogItem] {
        applyFilters(to: searchResults)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Pinned TOP Search Bar
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(theme.preset.highlight)
                    TextField("Search movies, series, anime…", text: $query)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .foregroundStyle(OrVioPalette.primaryText)
                    if !query.isEmpty {
                        Button {
                            query = ""
                            searchResults = []
                            searchError = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(OrVioPalette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(OrVioPalette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(searchFocused ? theme.preset.highlight.opacity(0.75) : Color.white.opacity(0.1), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, OrVioSpacing.screen)
                .padding(.top, OrVioSpacing.sm)

                // Category + Filter Button Row
                HStack(spacing: 8) {
                    if !isShowingSearch {
                        ForEach(Category.allCases) { cat in
                            Button {
                                category = cat
                            } label: {
                                Text(cat.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 8)
                                    .background(category == cat ? theme.preset.accent : OrVioPalette.surface)
                                    .foregroundStyle(category == cat ? theme.preset.onAccent : OrVioPalette.secondaryText)
                                    .overlay(
                                        Capsule().stroke(Color.white.opacity(category == cat ? 0.25 : 0.08), lineWidth: 0.75)
                                    )
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Text("\(filteredSearchResults.count) results")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(OrVioPalette.secondaryText)
                    }
                    Spacer()
                    Button {
                        showFilterSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text(activeFilterCount > 0 ? "Filters (\(activeFilterCount))" : "Filters")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(activeFilterCount == 0 ? OrVioPalette.surface : theme.preset.accent.opacity(0.28))
                        .foregroundStyle(activeFilterCount == 0 ? OrVioPalette.primaryText : theme.preset.highlight)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open filters")
                }
                .padding(.horizontal, OrVioSpacing.screen)

                ScrollView {
                    if isShowingSearch {
                        searchBody
                    } else {
                        discoverBody
                    }
                }
                .dockScrollObserver(onScrollDelta)
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    if isShowingSearch {
                        scheduleSearch(query, immediate: true)
                    } else {
                        await loadDiscover(reset: true)
                    }
                }
            }
            .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
            .navigationTitle("Discover")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CatalogItem.self) { item in
                DetailView(item: item, onPlay: onPlay)
            }
            .sheet(isPresented: $showFilterSheet) {
                OrVioFilterSheet(
                    genres: genres,
                    availableAddons: availableCatalogAddons,
                    selectedGenre: $selectedGenre,
                    releasePeriod: $releasePeriod,
                    minRating: $minRating,
                    sortOption: $sortOption,
                    watchedFilter: $watchedFilter,
                    selectedAddonId: $selectedAddonId,
                    theme: theme,
                    onReset: resetFilters,
                    onApply: {
                        showFilterSheet = false
                        Task { await loadDiscover(reset: true) }
                    }
                )
            }
            .onChange(of: query) { _, newValue in
                scheduleSearch(newValue, immediate: false)
            }
            .onChange(of: focusSearchTrigger) { _, shouldFocus in
                if shouldFocus {
                    focusSearchTrigger = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        searchFocused = true
                    }
                }
            }
            .task(id: "\(category.rawValue)|\(selectedGenre)|\(selectedAddonId)") {
                if let def = CatalogSortOption(rawValue: store.contentPrefs.defaultCatalogSort), sortOption == .defaultOrder {
                    sortOption = def
                }
                await loadDiscover(reset: true)
            }
        }
    }

    @ViewBuilder
    private var searchBody: some View {
        if isSearching {
            OrVioLoadingState(message: "Searching installed catalogs…", accent: theme.preset.highlight)
        } else if let searchError {
            OrVioEmptyState(
                title: "Search Failed",
                message: searchError,
                icon: "wifi.exclamationmark",
                actionTitle: "Retry",
                accent: theme.preset.highlight
            ) {
                scheduleSearch(query, immediate: true)
            }
        } else if filteredSearchResults.isEmpty {
            OrVioEmptyState(
                title: "No Results",
                message: activeFilterCount > 0
                    ? "No matches for \"\(query)\" with the active filters."
                    : "No matches found for \"\(query)\". Try another title or check installed add-ons.",
                icon: "film.stack",
                actionTitle: activeFilterCount > 0 ? "Clear Filters" : nil,
                accent: theme.preset.highlight,
                action: activeFilterCount > 0 ? resetFilters : nil
            )
        } else {
            itemGrid(filteredSearchResults)
                .padding(.bottom, OrVioSpacing.dockClearance)
        }
    }

    @ViewBuilder
    private var discoverBody: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            if !store.searchHistory.isEmpty {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.searchHistory.prefix(8), id: \.self) { term in
                                Button {
                                    query = term
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "clock")
                                            .font(.caption2)
                                        Text(term)
                                            .font(.caption.weight(.medium))
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(OrVioPalette.secondarySurface)
                                    .foregroundStyle(OrVioPalette.secondaryText)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                store.clearSearchHistory()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption2)
                                    .foregroundStyle(OrVioPalette.secondaryText)
                                    .padding(7)
                                    .background(OrVioPalette.surface)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search history")
                        }
                        .padding(.horizontal, OrVioSpacing.screen)
                    }
                }
            }

            if isLoadingDiscover && discoverItems.isEmpty {
                OrVioLoadingState(message: "Loading \(category.rawValue)…", accent: theme.preset.highlight)
            } else if let discoverError, discoverItems.isEmpty {
                OrVioEmptyState(
                    title: "Couldn't Load Discover",
                    message: discoverError,
                    icon: "wifi.exclamationmark",
                    actionTitle: "Retry",
                    accent: theme.preset.highlight
                ) {
                    Task { await loadDiscover(reset: true) }
                }
            } else if filteredDiscoverItems.isEmpty {
                OrVioEmptyState(
                    title: "No Matches",
                    message: "No titles match your current filters.",
                    icon: "line.3.horizontal.decrease.circle",
                    actionTitle: activeFilterCount > 0 ? "Reset Filters" : nil,
                    accent: theme.preset.highlight,
                    action: activeFilterCount > 0 ? resetFilters : nil
                )
            } else {
                itemGrid(filteredDiscoverItems)

                if canLoadMore {
                    Button {
                        Task { await loadDiscover(reset: false) }
                    } label: {
                        if isLoadingDiscover {
                            ProgressView().tint(theme.preset.highlight)
                        } else {
                            Text("Load More")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 24)
                                .padding(.vertical, 10)
                                .background(OrVioPalette.surface)
                                .foregroundStyle(OrVioPalette.primaryText)
                                .clipShape(Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
            }
        }
        .padding(.bottom, OrVioSpacing.dockClearance)
    }

    private func itemGrid(_ items: [CatalogItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items) { item in
                let saved = store.entry(for: item.id, type: item.type)
                NavigationLink(value: item) {
                    OrVioPosterCard(
                        title: item.name,
                        subtitle: store.contentPrefs.showCardYear ? (item.yearText ?? item.type.capitalized) : nil,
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
                .contextMenu {
                    Button {
                        store.toggleWatchlist(item)
                    } label: {
                        Label(
                            saved?.inWatchlist == true ? "Remove from Watchlist" : "Add to Watchlist",
                            systemImage: saved?.inWatchlist == true ? "bookmark.slash" : "bookmark"
                        )
                    }
                    Button {
                        store.toggleFavorite(item)
                    } label: {
                        Label(
                            saved?.isFavorite == true ? "Remove Favorite" : "Add to Favorites",
                            systemImage: saved?.isFavorite == true ? "heart.slash" : "heart"
                        )
                    }
                    Button {
                        store.toggleWatched(item)
                    } label: {
                        Label(
                            saved?.isWatched == true ? "Mark Unwatched" : "Mark Watched",
                            systemImage: saved?.isWatched == true ? "circle" : "checkmark.circle"
                        )
                    }
                }
            }
        }
        .padding(.horizontal, OrVioSpacing.screen)
    }

    private func applyFilters(to source: [CatalogItem]) -> [CatalogItem] {
        var result = source.filter { item in
            if releasePeriod != .all {
                let year = Int(String((item.releaseInfo ?? "").prefix(4))) ?? 0
                if year > 0 {
                    switch releasePeriod {
                    case .all: break
                    case .d2020s: if year < 2020 { return false }
                    case .d2010s: if year < 2010 || year > 2019 { return false }
                    case .d2000s: if year < 2000 || year > 2009 { return false }
                    case .classic: if year >= 2000 { return false }
                    }
                } else {
                    return false
                }
            }

            if minRating > 0 {
                let r = Double(item.imdbRating ?? "") ?? 0
                if r < minRating { return false }
            }

            if watchedFilter != .all {
                let saved = store.entry(for: item.id, type: item.type)
                switch watchedFilter {
                case .all: break
                case .unwatched: if saved?.isWatched == true { return false }
                case .watched: if saved?.isWatched != true { return false }
                case .inLibrary: if saved == nil { return false }
                }
            }

            return true
        }

        switch sortOption {
        case .defaultOrder: break
        case .titleAsc:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .yearNewest:
            result.sort { ($0.releaseInfo ?? "") > ($1.releaseInfo ?? "") }
        case .ratingHigh:
            result.sort { (Double($0.imdbRating ?? "") ?? 0) > (Double($1.imdbRating ?? "") ?? 0) }
        }
        return result
    }

    private func resetFilters() {
        selectedGenre = "All"
        releasePeriod = .all
        minRating = 0
        sortOption = .defaultOrder
        watchedFilter = .all
        selectedAddonId = ""
    }

    private func loadDiscover(reset: Bool) async {
        isLoadingDiscover = true
        discoverError = nil
        let addon = availableCatalogAddons.first { $0.manifest.id == selectedAddonId } ?? availableCatalogAddons.first ?? .defaultCinemeta
        let catId = addon.manifest.catalogs?.first(where: { $0.type == activeType })?.id ?? "top"
        let genre: String? = (category == .anime) ? (selectedGenre == "All" ? "Animation" : selectedGenre) : (selectedGenre == "All" ? nil : selectedGenre)
        let skip = reset ? 0 : discoverItems.count
        do {
            let fetched = try await AddonClient.shared.fetchCatalog(
                addon: addon,
                type: activeType,
                catalogId: catId,
                genre: genre,
                skip: skip
            )
            if reset {
                discoverItems = fetched
            } else {
                var seen = Set(discoverItems.map(\.uniqueKey))
                let uniqueNew = fetched.filter { seen.insert($0.uniqueKey).inserted }
                discoverItems.append(contentsOf: uniqueNew)
            }
            canLoadMore = fetched.count >= 15
        } catch {
            discoverError = error.localizedDescription
        }
        isLoadingDiscover = false
    }

    private func scheduleSearch(_ text: String, immediate: Bool) {
        searchTask?.cancel()
        searchError = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(320))
            }
            guard !Task.isCancelled else { return }
            let found = await AddonClient.shared.searchAll(addons: store.enabledAddons, query: trimmed)
            guard !Task.isCancelled else { return }
            searchResults = found
            isSearching = false
            if !found.isEmpty { store.recordSearch(trimmed) }
        }
    }
}

private struct OrVioFilterSheet: View {
    let genres: [String]
    let availableAddons: [InstalledAddon]
    @Binding var selectedGenre: String
    @Binding var releasePeriod: SearchView.ReleasePeriod
    @Binding var minRating: Double
    @Binding var sortOption: CatalogSortOption
    @Binding var watchedFilter: SearchView.WatchedFilter
    @Binding var selectedAddonId: String
    let theme: OrVioThemeManager
    let onReset: () -> Void
    let onApply: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Sort & Status") {
                    Picker("Sort By", selection: $sortOption) {
                        ForEach(CatalogSortOption.allCases) { opt in
                            Text(opt.rawValue).tag(opt)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("Watched Status", selection: $watchedFilter) {
                        ForEach(SearchView.WatchedFilter.allCases) { wf in
                            Text(wf.rawValue).tag(wf)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                Section("Release Period & Rating") {
                    Picker("Release Period", selection: $releasePeriod) {
                        ForEach(SearchView.ReleasePeriod.allCases) { rp in
                            Text(rp.rawValue).tag(rp)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("Minimum Rating", selection: $minRating) {
                        Text("Any").tag(0.0)
                        Text("6.0+").tag(6.0)
                        Text("7.0+").tag(7.0)
                        Text("8.0+").tag(8.0)
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                if availableAddons.count > 1 {
                    Section("Catalog Provider") {
                        Picker("Provider", selection: $selectedAddonId) {
                            Text("Default").tag("")
                            ForEach(availableAddons) { addon in
                                Text(addon.manifest.name).tag(addon.manifest.id)
                            }
                        }
                        .listRowBackground(OrVioPalette.surface)
                    }
                }

                Section("Genre") {
                    ForEach(genres, id: \.self) { g in
                        Button {
                            selectedGenre = g
                        } label: {
                            HStack {
                                Text(g).foregroundStyle(OrVioPalette.primaryText)
                                Spacer()
                                if selectedGenre == g {
                                    Image(systemName: "checkmark").foregroundStyle(theme.preset.highlight)
                                }
                            }
                        }
                        .listRowBackground(OrVioPalette.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.background)
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset", action: onReset)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", action: onApply)
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}
