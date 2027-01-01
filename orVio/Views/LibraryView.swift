import SwiftUI

struct LibraryView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    var onPlay: (PlaybackRequest) -> Void
    var onScrollDelta: (CGFloat) -> Void = { _ in }

    enum SectionFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case watching = "Watching"
        case watchlist = "Watchlist"
        case favorites = "Favorites"
        case recent = "Recent"
        case completed = "Completed"
        case movies = "Movies"
        case series = "Series"
        case anime = "Anime"
        case downloads = "Downloads"
        var id: String { rawValue }
    }

    @State private var filter: SectionFilter = .watching
    @State private var sortOption: LibrarySortOption = .recent
    @State private var searchQuery = ""
    @State private var pendingRemoval: LibraryEntry?
    @State private var pendingDownloadDelete: DownloadItem?
    @State private var downloadManager = DownloadManager.shared

    private var baseEntries: [LibraryEntry] {
        switch filter {
        case .all:       return store.library
        case .watching:  return store.continueWatching
        case .watchlist: return store.watchlist
        case .favorites: return store.favorites
        case .recent:    return store.recentlyWatched
        case .completed: return store.watched
        case .movies:    return store.library.filter { $0.type == "movie" }
        case .series:    return store.library.filter { $0.type == "series" }
        case .anime:     return store.library.filter { $0.type == "anime" }
        case .downloads: return []
        }
    }

    private var filteredEntries: [LibraryEntry] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = trimmed.isEmpty
            ? baseEntries
            : baseEntries.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }

        switch sortOption {
        case .recent:
            list.sort {
                let d0 = $0.lastWatchedAt ?? $0.addedAt
                let d1 = $1.lastWatchedAt ?? $1.addedAt
                return d0 > d1
            }
        case .titleAsc:
            list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .yearNewest:
            list.sort { ($0.releaseInfo ?? "") > ($1.releaseInfo ?? "") }
        case .progressHigh:
            list.sort { $0.progressFraction > $1.progressFraction }
        }
        return list
    }

    private var columns: [GridItem] {
        let minW: CGFloat = store.contentPrefs.compactCards ? 94 : 106
        return [GridItem(.adaptive(minimum: minW, maximum: 140), spacing: 12)]
    }

    private var cardSize: (CGFloat, CGFloat) {
        store.contentPrefs.compactCards ? (96, 144) : (112, 168)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // Inline Library Search + Sort Menu
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(OrVioPalette.secondaryText)
                        TextField("Search your library…", text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline)
                            .foregroundStyle(OrVioPalette.primaryText)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(OrVioPalette.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(OrVioPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Menu {
                        ForEach(LibrarySortOption.allCases) { opt in
                            Button {
                                sortOption = opt
                            } label: {
                                Label(opt.rawValue, systemImage: sortOption == opt ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OrVioPalette.primaryText)
                            .frame(width: 36, height: 36)
                            .background(OrVioPalette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .accessibilityLabel("Sort library")
                }
                .padding(.horizontal, OrVioSpacing.screen)
                .padding(.top, 4)

                // Filter pills with counts
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SectionFilter.allCases) { sec in
                            let count = countFor(sec)
                            Button {
                                filter = sec
                            } label: {
                                HStack(spacing: 5) {
                                    Text(sec.rawValue)
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.caption2.weight(.bold))
                                            .opacity(0.82)
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(filter == sec ? theme.preset.accent : OrVioPalette.surface)
                                .foregroundStyle(filter == sec ? theme.preset.onAccent : OrVioPalette.secondaryText)
                                .overlay(
                                    Capsule().stroke(Color.white.opacity(filter == sec ? 0.25 : 0.08), lineWidth: 0.75)
                                )
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, OrVioSpacing.screen)
                }

                ScrollView {
                    if filter == .downloads {
                        downloadsListBody
                    } else if filteredEntries.isEmpty {
                        OrVioEmptyState(
                            title: searchQuery.isEmpty ? "Nothing Here Yet" : "No Matching Titles",
                            message: searchQuery.isEmpty
                                ? "Save movies, series, or anime to your local library, or run the one-time import from Stremio in Settings."
                                : "No items in \(filter.rawValue) match \"\(searchQuery)\".",
                            icon: searchQuery.isEmpty ? "rectangle.stack" : "magnifyingglass",
                            accent: theme.preset.highlight
                        )
                    } else {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(filteredEntries) { entry in
                                let item = CatalogItem(
                                    id: entry.id,
                                    type: entry.type,
                                    name: entry.name,
                                    poster: entry.poster,
                                    background: entry.background,
                                    releaseInfo: entry.releaseInfo
                                )
                                NavigationLink(value: item) {
                                    OrVioPosterCard(
                                        title: entry.name,
                                        subtitle: entry.lastVideoTitle ?? (store.contentPrefs.showCardYear ? entry.releaseInfo : nil),
                                        imageURL: entry.poster,
                                        typeLabel: store.contentPrefs.showCardType ? entry.type : nil,
                                        isWatched: store.contentPrefs.showCardWatchedBadge && entry.isWatched,
                                        progress: entry.progressFraction > 0.01 ? entry.progressFraction : nil,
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
                                            entry.inWatchlist ? "Remove from Watchlist" : "Add to Watchlist",
                                            systemImage: entry.inWatchlist ? "bookmark.slash" : "bookmark"
                                        )
                                    }
                                    Button {
                                        store.toggleFavorite(item)
                                    } label: {
                                        Label(
                                            entry.isFavorite ? "Remove Favorite" : "Add to Favorites",
                                            systemImage: entry.isFavorite ? "heart.slash" : "heart"
                                        )
                                    }
                                    Button {
                                        store.toggleWatched(item)
                                    } label: {
                                        Label(
                                            entry.isWatched ? "Mark Unwatched" : "Mark Watched",
                                            systemImage: entry.isWatched ? "circle" : "checkmark.circle"
                                        )
                                    }
                                    Divider()
                                    Button(role: .destructive) {
                                        pendingRemoval = entry
                                    } label: {
                                        Label("Remove from Library", systemImage: "trash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, OrVioSpacing.screen)
                        .padding(.bottom, OrVioSpacing.dockClearance)
                    }
                }
                .dockScrollObserver(onScrollDelta)
                .scrollDismissesKeyboard(.interactively)
            }
            .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: CatalogItem.self) { item in
                DetailView(item: item, onPlay: onPlay)
            }
            .confirmationDialog(
                "Remove from Library?",
                isPresented: Binding(
                    get: { pendingRemoval != nil },
                    set: { if !$0 { pendingRemoval = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let entry = pendingRemoval {
                    Button("Remove \"\(entry.name)\"", role: .destructive) {
                        store.removeFromLibrary(id: entry.id, type: entry.type)
                        pendingRemoval = nil
                    }
                }
                Button("Cancel", role: .cancel) { pendingRemoval = nil }
            } message: {
                Text("This removes the title and its saved local watch progress.")
            }
            .confirmationDialog(
                "Delete Download?",
                isPresented: Binding(
                    get: { pendingDownloadDelete != nil },
                    set: { if !$0 { pendingDownloadDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let dl = pendingDownloadDelete {
                    Button("Delete \"\(dl.item.name)\"", role: .destructive) {
                        downloadManager.remove(id: dl.id)
                        pendingDownloadDelete = nil
                    }
                }
                Button("Cancel", role: .cancel) { pendingDownloadDelete = nil }
            } message: {
                Text("This permanently removes the offline file from this device.")
            }
        }
    }

    @ViewBuilder
    private var downloadsListBody: some View {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let list = trimmed.isEmpty
            ? downloadManager.items
            : downloadManager.items.filter { $0.item.name.localizedCaseInsensitiveContains(trimmed) }

        if list.isEmpty {
            OrVioEmptyState(
                title: "No Downloads Yet",
                message: "Tap the download icon next to any direct stream in Sources to save it offline and access it in the Files app.",
                icon: "arrow.down.circle",
                accent: theme.preset.highlight
            )
        } else {
            LazyVStack(spacing: 10) {
                ForEach(list) { dl in
                    HStack(spacing: 12) {
                        Color.clear
                            .frame(width: 52, height: 76)
                            .overlay {
                                OrVioRemoteImage(urlString: dl.item.poster, maxPixelSize: 180) {
                                    RoundedRectangle(cornerRadius: 8).fill(OrVioPalette.secondarySurface)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(dl.item.name)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(OrVioPalette.primaryText)
                                .lineLimit(1)
                            if let ep = dl.episodeTitle, !ep.isEmpty {
                                Text(ep)
                                    .font(.caption)
                                    .foregroundStyle(OrVioPalette.secondaryText)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 6) {
                                Text(dl.formattedProgress)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(OrVioPalette.secondaryText)
                                if let spd = dl.formattedSpeed {
                                    Text("· \(spd)")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(theme.preset.highlight)
                                }
                            }
                            if dl.state == .downloading || dl.state == .paused {
                                ProgressView(value: dl.progressFraction)
                                    .tint(theme.preset.highlight)
                            } else if dl.state == .failed, let err = dl.errorMessage {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(theme.preset.highlight)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        if dl.state == .completed {
                            Button {
                                let url = downloadManager.localFileURL(for: dl)
                                onPlay(PlaybackRequest(
                                    item: dl.item,
                                    videoId: dl.videoId,
                                    episodeTitle: dl.episodeTitle,
                                    streamURL: url,
                                    startAtSec: 0,
                                    previousEpisode: nil,
                                    nextEpisode: nil,
                                    subtitles: [],
                                    qualityHint: dl.qualityHint
                                ))
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(theme.preset.highlight)
                            }
                            .buttonStyle(.plain)
                        } else if dl.state == .downloading {
                            Button { downloadManager.pause(id: dl.id) } label: {
                                Image(systemName: "pause.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(OrVioPalette.primaryText)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button { downloadManager.resume(id: dl.id) } label: {
                                Image(systemName: "arrow.clockwise.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(theme.preset.highlight)
                            }
                            .buttonStyle(.plain)
                        }

                        Button(role: .destructive) {
                            pendingDownloadDelete = dl
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(OrVioPalette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(OrVioPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 0.6)
                    )
                }
            }
            .padding(.horizontal, OrVioSpacing.screen)
            .padding(.bottom, OrVioSpacing.dockClearance)
        }
    }

    private func countFor(_ sec: SectionFilter) -> Int {
        switch sec {
        case .all:       return store.library.count
        case .watching:  return store.continueWatching.count
        case .watchlist: return store.watchlist.count
        case .favorites: return store.favorites.count
        case .recent:    return store.recentlyWatched.count
        case .completed: return store.watched.count
        case .movies:    return store.library.filter { $0.type == "movie" }.count
        case .series:    return store.library.filter { $0.type == "series" }.count
        case .anime:     return store.library.filter { $0.type == "anime" }.count
        case .downloads: return downloadManager.items.count
        }
    }
}
