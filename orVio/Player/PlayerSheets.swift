import SwiftUI

// MARK: - Dedicated Audio Track Selection Sheet

struct PlayerAudioSheet: View {
    let vm: PlayerViewModel
    let theme: OrVioThemeManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if vm.audioTracks.isEmpty {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "speaker.wave.2")
                                .font(.title2)
                                .foregroundStyle(theme.preset.highlight)
                            Text("No Alternate Audio Tracks")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OrVioPalette.primaryText)
                            Text("The active stream has a single default audio track or hasn't finished exposing track metadata yet.")
                                .font(.caption)
                                .foregroundStyle(OrVioPalette.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .listRowBackground(OrVioPalette.surface)
                    }
                } else {
                    Section("Audio Tracks (\(vm.activeEngineKind.rawValue))") {
                        ForEach(vm.audioTracks) { track in
                            Button {
                                vm.selectAudioTrack(track)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(track.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(OrVioPalette.primaryText)
                                            .lineLimit(2)

                                        HStack(spacing: 6) {
                                            if let lang = track.languageCode, !lang.isEmpty {
                                                metaPill(lang)
                                            }
                                            if let codec = track.codec, !codec.isEmpty {
                                                metaPill(codec)
                                            }
                                            if let ch = track.channels, !ch.isEmpty {
                                                metaPill(ch)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(theme.preset.highlight)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .listRowBackground(OrVioPalette.surface)
                        }
                    }
                }

                if vm.activeCapabilities.supportsAudioDelay {
                    Section("Audio Sync") {
                        Stepper(
                            String(format: "Audio Delay: %+.2f s", vm.audioDelaySec),
                            value: Binding(
                                get: { vm.audioDelaySec },
                                set: { vm.setAudioDelay($0) }
                            ),
                            in: -5...5,
                            step: 0.25
                        )
                        .listRowBackground(OrVioPalette.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.background)
            .navigationTitle("Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func metaPill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(OrVioPalette.secondarySurface)
            .foregroundStyle(OrVioPalette.secondaryText)
            .clipShape(Capsule())
    }
}

// MARK: - Dedicated Subtitle Selection Sheet

struct PlayerSubtitleSheet: View {
    let vm: PlayerViewModel
    let theme: OrVioThemeManager
    @Environment(\.dismiss) private var dismiss

    private var isSubtitlesOff: Bool {
        vm.activeExternalSubtitleId == nil &&
        !vm.embeddedSubtitleTracks.contains(where: \.isSelected)
    }

    var body: some View {
        NavigationStack {
            List {
                if vm.isSwitchingSubtitle {
                    HStack(spacing: 10) {
                        ProgressView().tint(theme.preset.highlight)
                        Text("Loading subtitle track…")
                            .font(.subheadline)
                            .foregroundStyle(OrVioPalette.secondaryText)
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                if let err = vm.subtitleError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(theme.preset.highlight)
                        .listRowBackground(OrVioPalette.surface)
                }

                Section {
                    Button {
                        vm.turnSubtitlesOff()
                    } label: {
                        HStack {
                            Text("Off")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OrVioPalette.primaryText)
                            Spacer()
                            if isSubtitlesOff {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(theme.preset.highlight)
                            }
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                if !vm.embeddedSubtitleTracks.isEmpty {
                    Section("Embedded Subtitles") {
                        ForEach(vm.embeddedSubtitleTracks) { track in
                            Button {
                                vm.selectEmbeddedSubtitle(track)
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(OrVioPalette.primaryText)
                                            .lineLimit(2)
                                        HStack(spacing: 5) {
                                            if let lang = track.languageCode, !lang.isEmpty {
                                                pill(lang, accent: false)
                                            }
                                            if let fmt = Self.formatTag(for: track.name, fallback: track.codec) {
                                                pill(fmt, accent: false)
                                            }
                                            if track.isRTL {
                                                pill("RTL", accent: true)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if track.isSelected && vm.activeExternalSubtitleId == nil {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(theme.preset.highlight)
                                    }
                                }
                            }
                            .listRowBackground(OrVioPalette.surface)
                        }
                    }
                }

                if !vm.request.subtitles.isEmpty {
                    Section("Add-on Subtitles (Arabic RTL Supported)") {
                        ForEach(vm.request.subtitles.prefix(45)) { sub in
                            Button {
                                vm.selectExternalSubtitle(sub)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(sub.lang.uppercased())
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(OrVioPalette.primaryText)
                                    if let fmt = Self.formatTag(for: sub.url, fallback: nil) {
                                        pill(fmt, accent: false)
                                    }
                                    if sub.lang.lowercased().hasPrefix("ar") {
                                        pill("RTL", accent: true)
                                    }
                                    Spacer()
                                    if vm.activeExternalSubtitleId == sub.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(theme.preset.highlight)
                                    }
                                }
                            }
                            .listRowBackground(OrVioPalette.surface)
                        }
                    }
                }

                Section("Subtitle Sync") {
                    Stepper(
                        String(format: "Subtitle Delay: %+.2f s", vm.subtitleDelaySec),
                        value: Binding(
                            get: { vm.subtitleDelaySec },
                            set: { vm.setSubtitleDelay($0) }
                        ),
                        in: -10...10,
                        step: 0.25
                    )
                    .listRowBackground(OrVioPalette.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.background)
            .navigationTitle("Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func pill(_ text: String, accent: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(accent ? theme.preset.accent.opacity(0.32) : OrVioPalette.secondarySurface)
            .foregroundStyle(OrVioPalette.primaryText)
            .clipShape(Capsule())
    }

    private static func formatTag(for text: String, fallback: String?) -> String? {
        let low = text.lowercased()
        if low.contains(".ass") || low.contains("ssa") || low.contains("ass") { return "ASS" }
        if low.contains("pgs") || low.contains("hdmv") { return "PGS" }
        if low.contains("vobsub") || low.contains("dvdsub") { return "VobSub" }
        if low.contains(".vtt") || low.contains("webvtt") { return "VTT" }
        if low.contains(".srt") || low.contains("subrip") { return "SRT" }
        return fallback
    }
}

// MARK: - Dedicated Advanced Playback Settings Sheet

struct PlayerAdvancedSheet: View {
    let vm: PlayerViewModel
    let store: LocalStore
    let theme: OrVioThemeManager
    let onRequestEpisode: (CatalogItem, VideoEpisode) -> Void
    @Environment(\.dismiss) private var dismiss

    private let speeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        NavigationStack {
            List {
                // Active Engine & Capabilities
                Section("Playback Engine") {
                    LabeledContent("Active Engine", value: vm.activeEngineKind.rawValue)
                        .listRowBackground(OrVioPalette.surface)

                    ForEach(PlayerEngineKind.allCases) { kind in
                        Button {
                            dismiss()
                            vm.switchEngine(to: kind)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.rawValue)
                                        .foregroundStyle(OrVioPalette.primaryText)
                                    Text(kind == .vlc
                                         ? "MKV, HEVC, AV1, DTS/TrueHD, ASS/SSA, Audio Delay"
                                         : "Lowest power for native MP4/HLS/MOV + PiP")
                                        .font(.caption2)
                                        .foregroundStyle(OrVioPalette.secondaryText)
                                }
                                Spacer()
                                if vm.activeEngineKind == kind {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(theme.preset.highlight)
                                }
                            }
                        }
                        .listRowBackground(OrVioPalette.surface)
                    }
                }

                // Real Video Metadata & Decoder Status (never fabricates missing fields)
                Section("Video & Decoder Information") {
                    if let res = vm.videoInfo.resolutionText {
                        LabeledContent("Resolution", value: res)
                            .listRowBackground(OrVioPalette.surface)
                    }
                    if let vc = vm.videoInfo.videoCodec {
                        LabeledContent("Video Codec", value: vc)
                            .listRowBackground(OrVioPalette.surface)
                    }
                    if let ac = vm.videoInfo.audioCodec {
                        LabeledContent("Audio Codec", value: ac)
                            .listRowBackground(OrVioPalette.surface)
                    }
                    if let ct = vm.videoInfo.container {
                        LabeledContent("Container", value: ct)
                            .listRowBackground(OrVioPalette.surface)
                    }
                    if let fps = vm.videoInfo.fpsText {
                        LabeledContent("Frame Rate", value: fps)
                            .listRowBackground(OrVioPalette.surface)
                    }
                    LabeledContent("Hardware Decode", value: store.hardwareDecoding ? "Enabled" : "Software")
                        .listRowBackground(OrVioPalette.surface)
                    LabeledContent("Buffer Preset", value: store.bufferPreset.rawValue)
                        .listRowBackground(OrVioPalette.surface)
                }

                // Speed & Aspect Ratio
                Section("Display & Speed") {
                    Picker("Aspect Ratio", selection: Binding(
                        get: { vm.aspectMode },
                        set: { vm.setAspectMode($0) }
                    )) {
                        ForEach(PlayerAspectMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)

                    Picker("Playback Speed", selection: Binding(
                        get: { vm.speed },
                        set: { vm.setSpeed($0) }
                    )) {
                        ForEach(speeds, id: \.self) { s in
                            Text(s == 1.0 ? "1× (Normal)" : String(format: "%.2g×", s)).tag(s)
                        }
                    }
                    .listRowBackground(OrVioPalette.surface)
                }

                // Quick Sync Controls (engine-capability aware)
                Section("Sync Adjustments") {
                    Stepper(
                        String(format: "Subtitle Delay: %+.2f s", vm.subtitleDelaySec),
                        value: Binding(
                            get: { vm.subtitleDelaySec },
                            set: { vm.setSubtitleDelay($0) }
                        ),
                        in: -10...10,
                        step: 0.25
                    )
                    .listRowBackground(OrVioPalette.surface)

                    if vm.activeCapabilities.supportsAudioDelay {
                        Stepper(
                            String(format: "Audio Delay: %+.2f s", vm.audioDelaySec),
                            value: Binding(
                                get: { vm.audioDelaySec },
                                set: { vm.setAudioDelay($0) }
                            ),
                            in: -5...5,
                            step: 0.25
                        )
                        .listRowBackground(OrVioPalette.surface)
                    }
                }

                // Episode Navigation
                if vm.request.previousEpisode != nil || vm.request.nextEpisode != nil {
                    Section("Episodes") {
                        if let prev = vm.request.previousEpisode {
                            Button("Previous: \(prev.displayTitle)") {
                                dismiss()
                                vm.prepareToClose()
                                onRequestEpisode(vm.request.item, prev)
                            }
                            .listRowBackground(OrVioPalette.surface)
                        }
                        if let next = vm.request.nextEpisode {
                            Button("Next: \(next.displayTitle)") {
                                dismiss()
                                vm.prepareToClose()
                                onRequestEpisode(vm.request.item, next)
                            }
                            .listRowBackground(OrVioPalette.surface)
                        }
                    }
                }

                // External Player Handoff
                Section("Open In External Player") {
                    ForEach([ExternalPlayerOption.infuse, .vlc, .outplayer, .vidhub], id: \.self) { opt in
                        if let url = opt.deepLink(for: vm.request.streamURL) {
                            Link("Open in \(opt.rawValue)", destination: url)
                                .listRowBackground(OrVioPalette.surface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrVioPalette.background)
            .navigationTitle("Playback Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}
