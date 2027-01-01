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
        case best = "Best"
        case quality = "Quality"
        case size = "Size"
        case provider = "Add-on"
    }

    @State private var streams: [StreamSource] = []
    @State private var subtitles: [SubtitleTrack] = []
    @State private var sortMode: SortMode = .best
    @State private var selectedProvider: String = "All"
    @State private var isLoading = true
    @State private var downloadManager = DownloadManager.shared

    private var hasStreamAddons: Bool {
        store.enabledAddons.contains {
            $0.manifest.supportsResource("stream", type: item.type, itemId: videoId)
        }
    }

    private var providerNames: [String] {
        let unique = Set(streams.map(\.addonName))
        return ["All"] + unique.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var bestStreamId: String? {
        SmartStreamPicker.shared.pickBest(
            streams: streams,
            preferredAudioLang: store.titlePref(for: item.id)?.audioLanguage ?? store.preferredAudioLanguage,
            qualityCap: store.preferredQualityCap,
            hdrPref: store.hdrPreference
        )?.stream.id
    }

    private var filteredSortedStreams: [StreamSource] {
        let scoped = selectedProvider == "All" ? streams : streams.filter { $0.addonName == selectedProvider }
        switch sortMode {
        case .best:
            return SmartStreamPicker.shared.rank(
                streams: scoped,
                preferredAudioLang: store.titlePref(for: item.id)?.audioLanguage ?? store.preferredAudioLanguage,
                qualityCap: store.preferredQualityCap,
                hdrPref: store.hdrPreference
            ).map(\.stream)
        case .quality:
            return scoped.sorted {
                if $0.resolutionRank != $1.resolutionRank { return $0.resolutionRank > $1.resolutionRank }
                if $0.isDirectPlayable != $1.isDirectPlayable { return $0.isDirectPlayable && !$1.isDirectPlayable }
                return ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0)
            }
        case .size:
            return scoped.sorted { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        case .provider:
            return scoped.sorted { $0.addonName.localizedCaseInsensitiveCompare($1.addonName) == .orderedAscending }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !streams.isEmpty {
                    VStack(spacing: 8) {
                        // Add-on provider pill tabs (inspired by origin's sources tray)
                        if providerNames.count > 2 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 7) {
                                    ForEach(providerNames, id: \.self) { prov in
                                        let active = selectedProvider == prov
                                        Button {
                                            selectedProvider = prov
                                        } label: {
                                            Text(prov)
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(active ? theme.preset.accent : OrVioPalette.surface)
                                                .foregroundStyle(active ? theme.preset.onAccent : OrVioPalette.secondaryText)
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, OrVioSpacing.screen)
                            }
                        }

                        Picker("Sort", selection: $sortMode) {
                            ForEach(SortMode.allCases, id: \.self) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, OrVioSpacing.screen)

                        HStack {
                            Text("\(filteredSortedStreams.count) unique sources")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OrVioPalette.secondaryText)
                            Spacer()
                            if let bestId = bestStreamId, let best = streams.first(where: { $0.id == bestId }) {
                                Button {
                                    handleTap(best)
                                } label: {
                                    Label("Play Best", systemImage: "sparkles")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(theme.preset.highlight)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, OrVioSpacing.screen)
                    }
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
                } else if filteredSortedStreams.isEmpty {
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
                } else {
                    List {
                        if let offline = downloadManager.completedDownload(for: videoId) {
                            Section("Available Offline") {
                                Button {
                                    let url = downloadManager.localFileURL(for: offline)
                                    let req = PlaybackRequest(
                                        item: item,
                                        videoId: videoId,
                                        episodeTitle: episodeTitle,
                                        streamURL: url,
                                        startAtSec: resumeSec,
                                        previousEpisode: previousEpisode,
                                        nextEpisode: nextEpisode,
                                        subtitles: subtitles,
                                        qualityHint: offline.qualityHint
                                    )
                                    onPlay(req)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "arrow.down.circle.fill")
                                            .foregroundStyle(.green)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Play Downloaded Copy")
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(OrVioPalette.primaryText)
                                            Text(offline.formattedProgress)
                                                .font(.caption2)
                                                .foregroundStyle(OrVioPalette.secondaryText)
                                        }
                                        Spacer()
                                        Image(systemName: "play.fill")
                                            .foregroundStyle(theme.preset.highlight)
                                    }
                                }
                                .listRowBackground(OrVioPalette.secondarySurface)
                            }
                        }

                        Section {
                            ForEach(filteredSortedStreams) { s in
                                streamRow(s, isBest: s.id == bestStreamId)
                            }
                        }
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
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh sources")
                }
            }
            .task { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private func streamRow(_ s: StreamSource, isBest: Bool) -> some View {
        let isFailed = SmartStreamPicker.shared.isURLFailed(s.url)
        let existingDL = downloadManager.items.first { $0.sourceURL == s.url && $0.videoId == videoId }

        return HStack(alignment: .top, spacing: 10) {
            Button {
                handleTap(s)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if isBest {
                            Text("BEST")
                                .font(.system(size: 9, weight: .heavy))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.preset.accent)
                                .foregroundStyle(theme.preset.onAccent)
                                .clipShape(Capsule())
                        }
                        Text(s.addonName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.preset.highlight)
                        if let res = s.resolutionBadge { badge(res, accent: true) }
                        if let hdr = s.hdrBadge { badge(hdr, accent: false) }
                        if let lang = s.languageBadge { badge(lang, accent: false) }
                        Spacer()
                    }

                    if s.codecBadge != nil || s.audioCodecBadge != nil || s.containerBadge != nil || s.formattedSize != nil || isFailed {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                if isFailed { badge("Failed earlier", accent: false) }
                                if let codec = s.codecBadge { badge(codec, accent: false) }
                                if let audio = s.audioCodecBadge { badge(audio, accent: false) }
                                if let cont = s.containerBadge { badge(cont, accent: false) }
                                if let sz = s.formattedSize { badge(sz, accent: false) }
                            }
                        }
                    }

                    Text(s.title)
                        .font(.footnote)
                        .foregroundStyle(isFailed ? OrVioPalette.secondaryText : OrVioPalette.primaryText)
                        .lineLimit(3)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)

            if s.isDirectPlayable {
                Button {
                    if let dl = existingDL {
                        if dl.state == .downloading { downloadManager.pause(id: dl.id) }
                        else if dl.state == .paused || dl.state == .failed { downloadManager.resume(id: dl.id) }
                    } else {
                        downloadManager.enqueue(item: item, videoId: videoId, episodeTitle: episodeTitle, stream: s)
                    }
                } label: {
                    Group {
                        if existingDL?.state == .completed {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else if existingDL?.state == .downloading {
                            ProgressView().scaleEffect(0.75).tint(theme.preset.highlight)
                        } else {
                            Image(systemName: "arrow.down.circle").foregroundStyle(OrVioPalette.secondaryText)
                        }
                    }
                    .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(existingDL == nil ? "Download for offline playback" : "Download status")
            }
        }
        .listRowBackground(isBest ? OrVioPalette.secondarySurface : OrVioPalette.surface)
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
                containerHint: s.containerBadge,
                hdrHint: s.hdrBadge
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
