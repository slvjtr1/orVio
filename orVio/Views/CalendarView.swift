import SwiftUI

/// Calendar — 5th main destination.
/// Displays ONLY real release dates returned by installed metadata add-ons for series
/// inside the user's local Library. Zero invented or fabricated release schedules!
struct CalendarView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    var onPlay: (PlaybackRequest) -> Void
    var onScrollDelta: (CGFloat) -> Void = { _ in }

    enum Mode: String, CaseIterable, Identifiable {
        case upcoming = "Upcoming"
        case recent = "Recently Released"
        var id: String { rawValue }
    }

    enum TypeFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case series = "Series"
        case movie = "Movies"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .upcoming
    @State private var typeFilter: TypeFilter = .all
    @State private var entries: [CalendarReleaseItem] = []
    @State private var isLoading = false

    private var filteredEntries: [CalendarReleaseItem] {
        entries.filter { e in
            let modeMatch = mode == .upcoming ? e.isUpcoming : !e.isUpcoming
            let typeMatch: Bool
            switch typeFilter {
            case .all: typeMatch = true
            case .series: typeMatch = (e.type == "series" || e.type == "anime")
            case .movie: typeMatch = (e.type == "movie")
            }
            return modeMatch && typeMatch
        }
        .sorted { mode == .upcoming ? $0.releaseDate < $1.releaseDate : $0.releaseDate > $1.releaseDate }
    }

    private var groupedByDay: [(Date, [CalendarReleaseItem])] {
        let dict = Dictionary(grouping: filteredEntries, by: \.dayKey)
        return dict.keys.sorted(by: { mode == .upcoming ? $0 < $1 : $0 > $1 })
            .map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, OrVioSpacing.screen)
                .padding(.top, 4)

                HStack(spacing: 8) {
                    ForEach(TypeFilter.allCases) { tf in
                        Button {
                            typeFilter = tf
                        } label: {
                            Text(tf.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(typeFilter == tf ? theme.preset.accent : OrVioPalette.surface)
                                .foregroundStyle(typeFilter == tf ? theme.preset.onAccent : OrVioPalette.secondaryText)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, OrVioSpacing.screen)

                ScrollView {
                    if isLoading && entries.isEmpty {
                        OrVioLoadingState(message: "Checking real release dates for your Library…", accent: theme.preset.highlight)
                    } else if groupedByDay.isEmpty {
                        OrVioEmptyState(
                            title: mode == .upcoming ? "No Upcoming Releases" : "No Recent Releases",
                            message: store.library.isEmpty
                                ? "Add series or movies to your Library to track their real release dates here."
                                : "None of your tracked titles have verified \(mode == .upcoming ? "upcoming" : "recent") release dates from installed add-ons.",
                            icon: "calendar.badge.clock",
                            actionTitle: "Refresh",
                            accent: theme.preset.highlight
                        ) {
                            Task { await loadSchedule() }
                        }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(groupedByDay, id: \.0) { day, items in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(formatDay(day))
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(theme.preset.highlight)
                                        .padding(.horizontal, OrVioSpacing.screen)

                                    ForEach(items) { rel in
                                        NavigationLink(value: rel.parentItem) {
                                            HStack(spacing: 12) {
                                                Color.clear
                                                    .frame(width: 54, height: 80)
                                                    .overlay {
                                                        OrVioRemoteImage(urlString: rel.parentItem.poster, maxPixelSize: 180) {
                                                            RoundedRectangle(cornerRadius: 8).fill(OrVioPalette.secondarySurface)
                                                        }
                                                    }
                                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(rel.parentItem.name)
                                                        .font(.subheadline.weight(.bold))
                                                        .foregroundStyle(OrVioPalette.primaryText)
                                                        .lineLimit(1)
                                                    if let ep = rel.episodeTitle {
                                                        Text(ep)
                                                            .font(.caption)
                                                            .foregroundStyle(OrVioPalette.secondaryText)
                                                            .lineLimit(1)
                                                    }
                                                    Text(rel.type.capitalized)
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(theme.preset.highlight)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.forward")
                                                    .font(.caption)
                                                    .foregroundStyle(OrVioPalette.secondaryText)
                                            }
                                            .padding(10)
                                            .background(OrVioPalette.surface)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                    .stroke(Color.white.opacity(0.06), lineWidth: 0.6)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.horizontal, OrVioSpacing.screen)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, OrVioSpacing.dockClearance)
                    }
                }
                .dockScrollObserver(onScrollDelta)
                .refreshable { await loadSchedule() }
            }
            .background(OrVioPalette.ambientBackdrop(accent: theme.preset.accent))
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: CatalogItem.self) { item in
                DetailView(item: item, onPlay: onPlay)
            }
            .task {
                if entries.isEmpty { await loadSchedule() }
            }
        }
    }

    private func loadSchedule() async {
        isLoading = true
        let tracked = store.library.filter { $0.type == "series" || $0.type == "anime" }.prefix(18)
        let now = Date()
        let pastWindow = now.addingTimeInterval(-35 * 86400)
        let futureWindow = now.addingTimeInterval(90 * 86400)

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoStd = ISO8601DateFormatter()

        let addons = store.enabledAddons
        var collected: [CalendarReleaseItem] = []

        await withTaskGroup(of: [CalendarReleaseItem].self) { group in
            for entry in tracked {
                group.addTask {
                    guard let meta = try? await AddonClient.shared.fetchMeta(addons: addons, type: entry.type, id: entry.id),
                          let videos = meta.videos else { return [] }
                    let parent = meta.toCatalogItem()
                    var out: [CalendarReleaseItem] = []
                    for ep in videos {
                        guard let relStr = ep.released,
                              let date = isoFrac.date(from: relStr) ?? isoStd.date(from: relStr),
                              date >= pastWindow && date <= futureWindow else { continue }
                        out.append(CalendarReleaseItem(
                            id: "\(entry.id)-\(ep.id)",
                            parentItem: parent,
                            episodeTitle: ep.displayTitle,
                            releaseDate: date,
                            isUpcoming: date >= now,
                            type: entry.type
                        ))
                    }
                    return out
                }
            }
            for await batch in group {
                collected.append(contentsOf: batch)
            }
        }

        entries = collected
        isLoading = false
    }

    private func formatDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "TODAY" }
        if cal.isDateInTomorrow(date) { return "TOMORROW" }
        if cal.isDateInYesterday(date) { return "YESTERDAY" }
        let df = DateFormatter()
        df.dateStyle = .medium
        return df.string(from: date).uppercased()
    }
}
