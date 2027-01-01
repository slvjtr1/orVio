import SwiftUI

/// Dedicated full-catalog destination opened from any Home row's "See All" button.
/// Supports sorting, genre filtering, incremental pagination (skip), empty & retry states.
struct CatalogBrowseView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme

    let reference: CatalogReference
    var initialItems: [CatalogItem] = []
    var onPlay: (PlaybackRequest) -> Void

    @State private var items: [CatalogItem] = []
    @State private var sortOption: CatalogSortOption = .defaultOrder
    @State private var selectedGenre: String
    @State private var showFilter = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var canLoadMore = true

    private let genres = [
        "All", "Action", "Adventure", "Animation", "Comedy", "Crime",
        "Documentary", "Drama", "Family", "Fantasy", "Horror",
        "Mystery", "Romance", "Sci-Fi", "Thriller"
    ]

    init(reference: CatalogReference, initialItems: [CatalogItem] = [], onPlay: @escaping (PlaybackRequest) -> Void) {
        self.reference = reference
        self.initialItems = initialItems
        self.onPlay = onPlay
        _selectedGenre = State(initialValue: reference.genre ?? "All")
    }

    private var displayedItems: [CatalogItem] {
        switch sortOption {
        case .defaultOrder:
            return items
        case .titleAsc:
            return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .yearNewest:
            return items.sorted { ($0.releaseInfo ?? "") > ($1.releaseInfo ?? "") }
        case .ratingHigh:
            return items.sorted { (Double($0.imdbRating ?? "") ?? 0) > (Double($1.imdbRating ?? "") ?? 0) }
        }
    }

    private var columns: [GridItem] {
        let minW: CGFloat = store.contentPrefs.compactCards ? 94 : 106
        return [GridItem(.adaptive(minimum: minW, maximum: 140), spacing: 12)]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Menu {
                        ForEach(CatalogSortOption.allCases) { opt in
                            Button {
                                sortOption = opt
                            } label: {
                                Label(opt.rawValue, systemImage: sortOption == opt ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Label(sortOption.rawValue, systemImage: "arrow.up.arrow.down")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(OrVioPalette.surface)
                            .foregroundStyle(OrVioPalette.primaryText)
                            .clipShape(Capsule())
                    }

                    Button { showFilter = true } label: {
                        Label(selectedGenre == "All" ? "Genre" : selectedGenre, systemImage: "line.3.horizontal.decrease")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selectedGenre == "All" ? OrVioPalette.surface : theme.preset.accent.opacity(0.3))
                            .foregroundStyle(selectedGenre == "All" ? OrVioPalette.primaryText : theme.preset.highlight)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                    Text("\(displayedItems.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(OrVioPalette.secondaryText)
                }
                .padding(.horizontal, OrVioSpacing.screen)
                .padding(.top, 6)

                if isLoading && items.isEmpty {
                    OrVioLoadingState(message: "Loading \(reference.title)…", accent: theme.preset.highlight)
                } else if let errorMessage, items.isEmpty {
                    OrVioEmptyState(
                        title: "Couldn't Load Catalog",
                        message: errorMessage,
                        icon: "wifi.exclamationmark",
                        actionTitle: "Retry",
                        accent: theme.preset.highlight
                    ) {
                        Task { await load(reset: true) }
                    }
                } else if displayedItems.isEmpty {
                    OrVioEmptyState(
                        title: "No Titles Found",
                        message: "Try another genre filter or refresh this catalog.",
                        icon: "film.stack",
                        accent: theme.preset.highlight
                    )
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(displayedItems) { item in
                            let saved = store.entry(for: item.id, type: item.type)
                            NavigationLink(value: item) {
                                OrVioPosterCard(
                                    title: item.name,
                                    subtitle: store.contentPrefs.showCardYear ? item.yearText : nil,
                                    imageURL: item.poster,
                                    typeLabel: store.contentPrefs.showCardType ? item.type : nil,
                                    isWatched: store.contentPrefs.showCardWatchedBadge && (saved?.isWatched ?? false),
                                    width: store.contentPrefs.compactCards ? 96 : 112,
                                    height: store.contentPrefs.compactCards ? 144 : 168,
                                    accent: theme.preset.highlight
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, OrVioSpacing.screen)

                    if canLoadMore {
                        Button {
                            Task { await load(reset: false) }
                        } label: {
                            if isLoading {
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
                        .padding(.top, 8)
                    }
                }
            }
            .padding(.bottom, OrVioSpacing.dockClearance)
        }
        .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
        .navigationTitle(reference.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showFilter) {
            NavigationStack {
                List(genres, id: \.self) { g in
                    Button {
                        selectedGenre = g
                        showFilter = false
                        Task { await load(reset: true) }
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
                .scrollContentBackground(.hidden)
                .background(OrVioPalette.background)
                .navigationTitle("Filter Genre")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
        .task {
            if let def = CatalogSortOption(rawValue: store.contentPrefs.defaultCatalogSort) {
                sortOption = def
            }
            if items.isEmpty {
                if !initialItems.isEmpty && selectedGenre == (reference.genre ?? "All") {
                    items = initialItems
                } else {
                    await load(reset: true)
                }
            }
        }
    }

    private func load(reset: Bool) async {
        isLoading = true
        errorMessage = nil
        let addon = store.enabledAddons.first { $0.manifest.id == reference.addonId } ?? .defaultCinemeta
        let skip = reset ? 0 : items.count
        let genre = selectedGenre == "All" ? nil : selectedGenre
        do {
            let fetched = try await AddonClient.shared.fetchCatalog(
                addon: addon,
                type: reference.type,
                catalogId: reference.catalogId,
                genre: genre,
                skip: skip
            )
            if reset {
                items = fetched
            } else {
                var seen = Set(items.map(\.uniqueKey))
                let uniqueNew = fetched.filter { seen.insert($0.uniqueKey).inserted }
                items.append(contentsOf: uniqueNew)
            }
            canLoadMore = fetched.count >= 15
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
