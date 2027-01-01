import SwiftUI

struct SourcesSheet: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let item: CatalogItem
    let videoId: String
    let episodeTitle: String?
    let previousEpisode: VideoEpisode?
    let nextEpisode: VideoEpisode?
    let resumeSec: Double
    let onPlay: (PlaybackRequest) -> Void

    enum SortMode: String, CaseIterable {
        case quality = "Quality"
        case size = "Size"
        case provider = "Add-on"
    }

    @State private var streams: [StreamSource] = []
    @State private var subtitles: [SubtitleTrack] = []
    @State private var sortMode: SortMode = .quality
    @State private var groupByAddon = false
    @State private var isLoading = true

    private var hasStreamAddons: Bool {
        store.enabledAddons.contains {
            $0.manifest.supportsResource("stream", type: item.type, itemId: videoId)
        }
    }

    private var sortedStreams: [StreamSource] {
        switch sortMode {
        case .quality:
            return streams.sorted {
                if $0.resolutionRank != $1.resolutionRank { return $0.resolutionRank > $1.resolutionRank }
                if $0.isDirectPlayable != $1.isDirectPlayable { return $0.isDirectPlayable && !$1.isDirectPlayable }
                return ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0)
            }
        case .size:
            return streams.sorted { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        case .provider:
            return streams.sorted { $0.addonName.localizedCaseInsensitiveCompare($1.addonName) == .orderedAscending }
        }
    }

    private var groupedStreams: [(String, [StreamSource])] {
        let dict = Dictionary(grouping: sortedStreams, by: \.addonName)
        return dict.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !streams.isEmpty {
                    VStack(spacing: 8) {
                        Picker("Sort", selection: $sortMode) {
                            ForEach(SortMode.allCases, id: \.self) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack {
                            Text("\(streams.count) unique sources")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OrVioPalette.secondaryText)
                            Spacer()
                            Button {
                                groupByAddon.toggle()
                            } label: {
                                Label(
                                    groupByAddon ? "Grouped" : "Flat List",
                                    systemImage: groupByAddon ? "rectangle.3.group" : "list.bullet"
                                )
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.preset.highlight)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, OrVioSpacing.screen)
                    .padding(.vertical, 10)
                }

                if isLoading {
                    OrVioLoadingState(message: "Querying installed stream add-ons…", accent: theme.preset.highlight)
                        .frame(maxHeight: .infinity)
                } else if !hasStreamAddons {
                    OrVioEmptyState(
                        title: "No Stream Add-ons Installed",
                        message: "Install a stream add-on in Settings → Add-ons & Integrations, or run the one-time local import from Stremio.",
                        icon: "puzzlepiece.extension",
                        accent: theme.preset.highlight
                    )
                    .frame(maxHeight: .infinity)
                } else if sortedStreams.isEmpty {
                    OrVioEmptyState(
                        title: "No Streams Found",
                        message: "None of your enabled add-ons returned a stream for this title.",
                        icon: "exclamationmark.triangle",
                        actionTitle: "Retry",
                        accent: theme.preset.highlight
                    ) {
                        Task { await load() }
                    }
                    .frame(maxHeight: .infinity)
                } else if groupByAddon {
                    List {
                        ForEach(groupedStreams, id: \.0) { provider, providerStreams in
                            Section(provider) {
                                ForEach(providerStreams) { s in
                                    streamRow(s)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                } else {
                    List(sortedStreams) { s in
                        streamRow(s)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(OrVioPalette.background)
            .navigationTitle(episodeTitle ?? item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh sources")
                }
            }
            .task { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private func streamRow(_ s: StreamSource) -> some View {
        Button {
            handleTap(s)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(s.addonName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.preset.highlight)
                    if let res = s.resolutionBadge { badge(res, accent: true) }
                    if let hdr = s.hdrBadge { badge(hdr, accent: false) }
                    if let lang = s.languageBadge { badge(lang, accent: false) }
                    Spacer()
                    Image(systemName: s.isDirectPlayable ? "play.fill" : "arrow.up.right.square")
                        .font(.caption)
                        .foregroundStyle(OrVioPalette.secondaryText)
                }

                // Only display genuinely parsed real metadata badges
                if s.codecBadge != nil || s.audioCodecBadge != nil || s.containerBadge != nil || s.formattedSize != nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            if let codec = s.codecBadge { badge(codec, accent: false) }
                            if let audio = s.audioCodecBadge { badge(audio, accent: false) }
                            if let cont = s.containerBadge { badge(cont, accent: false) }
                            if let sz = s.formattedSize { badge(sz, accent: false) }
                        }
                    }
                }

                Text(s.title)
                    .font(.footnote)
                    .foregroundStyle(OrVioPalette.primaryText)
                    .lineLimit(3)
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(OrVioPalette.surface)
    }

    private func badge(_ text: String, accent: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(accent ? theme.preset.accent.opacity(0.32) : OrVioPalette.secondarySurface)
            .foregroundStyle(OrVioPalette.primaryText)
            .clipShape(Capsule())
    }

    private func handleTap(_ s: StreamSource) {
        if let raw = s.url, let url = URL(string: raw), s.isDirectPlayable {
            if store.preferredExternalPlayer != .none,
               let ext = store.preferredExternalPlayer.deepLink(for: url) {
                openURL(ext)
                dismiss()
                return
            }
            let req = PlaybackRequest(
                item: item,
                videoId: videoId,
                episodeTitle: episodeTitle,
                streamURL: url,
                startAtSec: resumeSec,
                previousEpisode: previousEpisode,
                nextEpisode: nextEpisode,
                subtitles: subtitles,
                qualityHint: s.resolutionBadge ?? s.codecBadge,
                codecHint: s.codecBadge,
                audioHint: s.audioCodecBadge,
                containerHint: s.containerBadge
            )
            onPlay(req)
        } else if let ext = s.externalUrl, let url = URL(string: ext) {
            openURL(url)
            dismiss()
        }
    }

    private func load() async {
        isLoading = true
        async let st = AddonClient.shared.fetchStreams(addons: store.enabledAddons, type: item.type, videoId: videoId)
        async let sb = AddonClient.shared.fetchSubtitles(addons: store.enabledAddons, type: item.type, videoId: videoId)
        let (s, sub) = await (st, sb)
        streams = s
        subtitles = sub
        isLoading = false
    }
}
