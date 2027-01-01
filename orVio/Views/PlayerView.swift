import SwiftUI
import AVKit

/// orVio 2.0.0 — Flagship Dual-Engine Cinema Player
/// Explicit non-overlapping Z-index layering keeps all controls 100% responsive
/// before, during, and after the first video frame on both MobileVLCKit and AVPlayer.
struct PlayerView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let request: PlaybackRequest
    let onClose: () -> Void
    let onRequestEpisode: (CatalogItem, VideoEpisode) -> Void

    @State private var vm: PlayerViewModel?
    @State private var showDiagnostics = false
    @State private var pinchActive = false

    private var seekStep: Double { Double(store.seekDurationSec) }

    private var seekBackwardIcon: String {
        [5, 10, 15, 30].contains(store.seekDurationSec) ? "gobackward.\(store.seekDurationSec)" : "gobackward.10"
    }

    private var seekForwardIcon: String {
        [5, 10, 15, 30].contains(store.seekDurationSec) ? "goforward.\(store.seekDurationSec)" : "goforward.10"
    }

    private var subColor: Color {
        let opt = SubtitleColorOption(rawValue: store.subtitleStyle.colorOption) ?? .white
        return Color(hex: opt.hex)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // zIndex 0: Obsidian backing
                Color.black.ignoresSafeArea().zIndex(0)

                if let vm {
                    // zIndex 1: Strictly non-interactive video rendering surface (hitTest -> nil!)
                    if !vm.state.isFailure {
                        videoSurfaceLayer(vm: vm)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .zIndex(1)
                    }

                    // zIndex 2: Cinematic Loading Artwork Overlay (never blocks touches)
                    if vm.shouldShowLoadingArtwork {
                        PlayerLoadingOverlay(
                            item: request.item,
                            episodeTitle: request.episodeTitle,
                            state: vm.state,
                            engineKind: vm.activeEngineKind,
                            theme: theme
                        )
                        .transition(.opacity)
                        .zIndex(2)
                    }

                    // zIndex 3: External Arabic RTL / Styled Subtitle Overlay (strictly non-interactive)
                    if let cue = vm.currentSubtitleCue, !vm.state.isFailure, vm.hasRenderedFirstFrame {
                        externalSubtitleOverlay(cue: cue, controlsVisible: vm.controlsVisible && !vm.isControlsLocked)
                            .allowsHitTesting(false)
                            .zIndex(3)
                    }

                    // zIndex 4: Dedicated tap / double-tap / pinch catcher strictly BELOW controls overlay
                    if !vm.state.isFailure && !vm.state.isCompleted && vm.hasRenderedFirstFrame {
                        gestureSurface(vm: vm, size: geo.size)
                            .zIndex(4)
                    }

                    // zIndex 5: Permanently mounted Controls Overlay (or Lock Pill when locked)
                    if !vm.state.isFailure && !vm.state.isCompleted {
                        if vm.isControlsLocked {
                            lockOverlay(vm: vm)
                                .opacity(vm.controlsVisible ? 1 : 0)
                                .allowsHitTesting(vm.controlsVisible)
                                .animation(.easeInOut(duration: 0.2), value: vm.controlsVisible)
                                .zIndex(5)
                        } else {
                            controlsOverlay(vm: vm, size: geo.size)
                                .opacity(vm.controlsVisible || vm.shouldShowLoadingArtwork ? 1 : 0)
                                .allowsHitTesting(vm.controlsVisible || vm.shouldShowLoadingArtwork)
                                .animation(.easeInOut(duration: 0.22), value: vm.controlsVisible)
                                .zIndex(5)
                        }
                    }

                    // zIndex 6: Double-tap seek feedback ripple / buffering pill / Next-episode card
                    if let fb = vm.doubleTapFeedback {
                        doubleTapPill(text: fb.text, isForward: fb.isForward)
                            .allowsHitTesting(false)
                            .zIndex(6)
                    } else if vm.shouldShowMidPlaybackBufferPill {
                        VStack {
                            HStack(spacing: 8) {
                                ProgressView().tint(theme.preset.highlight).scaleEffect(0.85)
                                Text(vm.state.statusLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.68))
                            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                            .clipShape(Capsule())
                        }
                        .allowsHitTesting(false)
                        .zIndex(6)
                    }

                    if vm.shouldShowNextEpisodeCard, let next = request.nextEpisode {
                        nextEpisodeFloatingCard(vm: vm, next: next)
                            .zIndex(6)
                    }

                    // zIndex 7: Explicit Error or Completed Overlay
                    if case .failed(let failure) = vm.state {
                        errorOverlay(vm: vm, failure: failure)
                            .zIndex(7)
                    } else if case .completed = vm.state {
                        completedOverlay(vm: vm)
                            .zIndex(7)
                    }
                }
            }
            .onChange(of: geo.size) { _, newSize in
                vm?.updateContainerSize(newSize)
            }
            .onAppear {
                if vm == nil {
                    let created = PlayerViewModel(request: request, store: store)
                    created.updateContainerSize(geo.size)
                    vm = created
                    created.startIfNeeded()
                } else {
                    vm?.updateContainerSize(geo.size)
                    vm?.startIfNeeded()
                }
            }
        }
        .interactiveDismissDisabled(true)
        .statusBarHidden(!(vm?.controlsVisible ?? true))
        .onChange(of: scenePhase) { _, newPhase in
            vm?.handleScenePhase(newPhase)
        }
        .onDisappear {
            vm?.prepareToClose()
        }
        .sheet(item: Binding(
            get: { vm?.activeSheet },
            set: { vm?.activeSheet = $0 }
        )) { sheet in
            if let vm {
                switch sheet {
                case .audio:
                    PlayerAudioSheet(vm: vm, theme: theme)
                case .subtitles:
                    PlayerSubtitleSheet(vm: vm, theme: theme)
                case .advanced:
                    PlayerAdvancedSheet(
                        vm: vm,
                        store: store,
                        theme: theme,
                        onRequestEpisode: { item, targetEp in
                            vm.activeSheet = nil
                            vm.prepareToClose()
                            onRequestEpisode(item, targetEp)
                        }
                    )
                }
            }
        }
    }

    // MARK: - Gesture Layer (Double-tap seek + Single-tap toggle + Pinch Fit/Fill)

    private func gestureSurface(vm: PlayerViewModel, size: CGSize) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    vm.handleDoubleTapSeek(isForward: false)
                }
                .onTapGesture(count: 1) {
                    vm.toggleControlsVisibility()
                }
                .accessibilityLabel("Rewind or toggle controls")

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    vm.handleDoubleTapSeek(isForward: true)
                }
                .onTapGesture(count: 1) {
                    vm.toggleControlsVisibility()
                }
                .accessibilityLabel("Forward or toggle controls")
        }
        .ignoresSafeArea()
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    guard !vm.isControlsLocked, !pinchActive else { return }
                    if value > 1.18 {
                        pinchActive = true
                        if vm.aspectMode != .fill { vm.setAspectMode(.fill) }
                    } else if value < 0.84 {
                        pinchActive = true
                        if vm.aspectMode != .fit { vm.setAspectMode(.fit) }
                    }
                }
                .onEnded { _ in
                    pinchActive = false
                }
        )
    }

    private func doubleTapPill(text: String, isForward: Bool) -> some View {
        HStack {
            if isForward { Spacer() }
            VStack(spacing: 4) {
                Image(systemName: isForward ? seekForwardIcon : seekBackwardIcon)
                    .font(.title2.weight(.bold))
                Text(text)
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(Color.black.opacity(0.68))
            .overlay(Capsule().stroke(theme.preset.highlight.opacity(0.55), lineWidth: 1))
            .clipShape(Capsule())
            .padding(.horizontal, 38)
            if !isForward { Spacer() }
        }
    }

    private func lockOverlay(vm: PlayerViewModel) -> some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    vm.toggleControlsLock()
                } label: {
                    Label("Tap to Unlock", systemImage: "lock.open.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background {
                            Capsule().fill(.clear).glassEffect(.regular.tint(theme.preset.accent.opacity(0.42)), in: .capsule)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 20)
            Spacer()
        }
    }

    private func nextEpisodeFloatingCard(vm: PlayerViewModel, next: VideoEpisode) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text("UP NEXT")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(theme.preset.highlight)
                    Text(next.displayTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Button {
                            vm.prepareToClose()
                            dismiss()
                            onRequestEpisode(request.item, next)
                        } label: {
                            Label("Play Next", systemImage: "play.fill")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(theme.preset.accent)
                                .foregroundStyle(theme.preset.onAccent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button("Dismiss") {
                            vm.nextEpisodeDismissed = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OrVioPalette.secondaryText)
                    }
                }
                .padding(14)
                .frame(maxWidth: 260, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.78))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(theme.preset.highlight.opacity(0.3), lineWidth: 0.8)
                        )
                }
                .padding(.trailing, 18)
                .padding(.bottom, vm.controlsVisible ? 116 : 24)
            }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    // MARK: - Video Surface Layer

    @ViewBuilder
    private func videoSurfaceLayer(vm: PlayerViewModel) -> some View {
        if vm.activeEngineKind == .av {
            PersistentUIViewHost(uiView: vm.avEngine.surfaceView)
        } else {
            PersistentUIViewHost(uiView: vm.vlcEngine.surfaceView)
        }
    }

    // MARK: - Controls Overlay

    private func controlsOverlay(vm: PlayerViewModel, size: CGSize) -> some View {
        let isCompactWidth = size.width < 410
        let centerSpacing: CGFloat = isCompactWidth ? 22 : 34

        return ZStack {
            VStack {
                LinearGradient(colors: [Color.black.opacity(0.68), Color.clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
                Spacer()
                LinearGradient(colors: [Color.clear, Color.black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 148)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // TOP BAR
                HStack(spacing: 10) {
                    Button { exitPlayer() } label: {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background {
                                Circle().fill(.clear).glassEffect(.regular, in: .circle).allowsHitTesting(false)
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close player")

                    if vm.hasRenderedFirstFrame {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(request.item.name)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                if let ep = request.episodeTitle, !ep.isEmpty {
                                    Text(ep)
                                } else if let y = request.item.yearText {
                                    Text(y)
                                }
                                Text("· \(request.streamURL.isFileURL ? "Offline" : vm.activeEngineKind.rawValue)")
                                    .foregroundStyle(theme.preset.highlight)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if vm.hasRenderedFirstFrame {
                        Button { vm.toggleControlsLock() } label: {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background {
                                    Circle().fill(.clear).glassEffect(.regular, in: .circle).allowsHitTesting(false)
                                }
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Lock controls")
                    }

                    ZStack {
                        Circle()
                            .fill(.clear)
                            .glassEffect(.regular, in: .circle)
                            .allowsHitTesting(false)
                        AirPlayRouteButton(accent: theme.preset.highlight)
                            .frame(width: 44, height: 44)
                    }
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                Spacer()

                // CENTER TRANSPORT CLUSTER
                if vm.hasRenderedFirstFrame {
                    GlassEffectContainer(spacing: centerSpacing) {
                        HStack(spacing: centerSpacing) {
                            Button { vm.seek(by: -seekStep) } label: {
                                Image(systemName: seekBackwardIcon)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 56, height: 56)
                                    .background {
                                        Circle().fill(.clear).glassEffect(.regular, in: .circle).allowsHitTesting(false)
                                    }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Rewind \(store.seekDurationSec) seconds")

                            Button { vm.togglePlayPause() } label: {
                                Image(systemName: vm.isPlayButtonShowingPause ? "pause.fill" : "play.fill")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 76, height: 76)
                                    .background {
                                        Circle().fill(.clear).glassEffect(
                                            .regular.tint(theme.preset.accent.opacity(0.58)),
                                            in: .circle
                                        )
                                        .allowsHitTesting(false)
                                    }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(vm.isPlayButtonShowingPause ? "Pause" : "Play")

                            Button { vm.seek(by: seekStep) } label: {
                                Image(systemName: seekForwardIcon)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 56, height: 56)
                                    .background {
                                        Circle().fill(.clear).glassEffect(.regular, in: .circle).allowsHitTesting(false)
                                    }
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Forward \(store.seekDurationSec) seconds")
                        }
                    }
                }

                Spacer()

                // BOTTOM CINEMA BAR
                if vm.hasRenderedFirstFrame {
                    VStack(spacing: 8) {
                        PlayerTimelineView(
                            currentTime: vm.currentTime,
                            duration: vm.duration,
                            bufferedTime: vm.bufferedTime,
                            isScrubbing: vm.isScrubbing,
                            previewImage: vm.scrubPreviewImage,
                            scrubDeltaSec: vm.scrubDeltaSec,
                            accentColor: theme.preset.accent,
                            highlightColor: theme.preset.highlight,
                            onBeginScrub: { vm.beginScrubbing() },
                            onChangeScrub: { vm.updateScrubbing(to: $0) },
                            onEndScrub: { vm.endScrubbing(at: $0) }
                        )

                        HStack(spacing: isCompactWidth ? 6 : 8) {
                            if let res = vm.videoInfo.resolutionText ?? request.qualityHint, !res.isEmpty {
                                Text(res)
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.15))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 4)

                            if let prev = request.previousEpisode, !isCompactWidth {
                                pillButton(icon: "backward.end.fill", label: "Previous episode") {
                                    vm.prepareToClose()
                                    dismiss()
                                    onRequestEpisode(request.item, prev)
                                }
                            }

                            pillButton(
                                icon: "captions.bubble",
                                label: "Subtitles",
                                highlighted: vm.activeExternalSubtitleId != nil || vm.embeddedSubtitleTracks.contains(where: \.isSelected)
                            ) {
                                vm.activeSheet = .subtitles
                            }

                            pillButton(icon: "speaker.wave.2", label: "Audio tracks") {
                                vm.activeSheet = .audio
                            }

                            Button { vm.cycleSpeed() } label: {
                                Text(vm.speed == 1.0 ? "1×" : String(format: "%.2g×", vm.speed))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .background {
                                        Capsule().fill(.clear).glassEffect(.regular, in: .capsule).allowsHitTesting(false)
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Playback speed \(String(format: "%.2g", vm.speed))x")

                            pillButton(
                                icon: vm.isLandscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                label: vm.isLandscape ? "Exit landscape fullscreen" : "Enter landscape fullscreen"
                            ) {
                                vm.toggleOrientation()
                            }

                            pillButton(icon: "slider.horizontal.3", label: "Playback settings") {
                                vm.activeSheet = .advanced
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func pillButton(icon: String, label: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(highlighted ? theme.preset.highlight : .white)
                .frame(width: 34, height: 32)
                .background {
                    Capsule().fill(.clear).glassEffect(
                        highlighted ? .regular.tint(theme.preset.accent.opacity(0.35)) : .regular,
                        in: .capsule
                    )
                    .allowsHitTesting(false)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func externalSubtitleOverlay(cue: SubtitleCue, controlsVisible: Bool) -> some View {
        VStack {
            Spacer()
            Text(cue.text)
                .font(.system(
                    size: CGFloat(18.0 * store.subtitleStyle.fontScale),
                    weight: store.subtitleStyle.boldText ? .semibold : .regular
                ))
                .foregroundStyle(subColor)
                .multilineTextAlignment(.center)
                .environment(\.layoutDirection, cue.isRTL ? .rightToLeft : .leftToRight)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Color.black.opacity(store.subtitleStyle.backgroundOpacity)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                )
                .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                .padding(.horizontal, 24)
                .padding(.bottom, CGFloat(store.subtitleStyle.bottomOffset + (controlsVisible ? 104 : 12)))
        }
    }

    private func errorOverlay(vm: PlayerViewModel, failure: PlayerFailure) -> some View {
        ZStack {
            OrVioPalette.ambientBackdrop(accent: theme.preset.accent)
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(theme.preset.highlight)
                Text(failure.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(OrVioPalette.primaryText)
                Text(failure.userMessage)
                    .font(.subheadline)
                    .foregroundStyle(OrVioPalette.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                HStack(spacing: 12) {
                    if failure.canRetry {
                        Button("Retry") { vm.retry() }
                            .buttonStyle(.borderedProminent)
                            .tint(theme.preset.accent)
                    }
                    if vm.activeEngineKind == .av {
                        Button("Try VLC / FFmpeg") { vm.switchEngine(to: .vlc) }
                            .buttonStyle(.bordered)
                            .tint(theme.preset.highlight)
                    }
                    Button("Back") { exitPlayer() }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
                .padding(.top, 4)

                DisclosureGroup("Diagnostics", isExpanded: $showDiagnostics) {
                    Text(failure.diagnosticDetails)
                        .font(.caption.monospaced())
                        .foregroundStyle(OrVioPalette.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(OrVioPalette.secondaryText)
                .padding(.horizontal, 32)
                .padding(.top, 10)
            }
        }
    }

    private func completedOverlay(vm: PlayerViewModel) -> some View {
        let currentMark = store.tasteMark(for: request.item.id, type: request.item.type)
        return ZStack {
            Color.black.opacity(0.88).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(theme.preset.highlight)
                Text("Finished Playing")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(OrVioPalette.primaryText)
                Text(request.episodeTitle ?? request.item.name)
                    .font(.subheadline)
                    .foregroundStyle(OrVioPalette.secondaryText)

                // Quick Taste Prompt (100% local)
                HStack(spacing: 10) {
                    ForEach([TasteMark.love, .like, .notForMe]) { mark in
                        let selected = currentMark == mark
                        Button {
                            store.setTasteMark(selected ? .none : mark, for: request.item)
                        } label: {
                            Label(mark.label, systemImage: mark.icon)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(selected ? theme.preset.accent.opacity(0.38) : OrVioPalette.surface)
                                .foregroundStyle(selected ? theme.preset.highlight : OrVioPalette.primaryText)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)

                HStack(spacing: 12) {
                    Button { vm.replay() } label: {
                        Label("Replay", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)

                    if let next = request.nextEpisode {
                        Button {
                            vm.prepareToClose()
                            dismiss()
                            onRequestEpisode(request.item, next)
                        } label: {
                            Label("Next Episode", systemImage: "forward.end.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.preset.accent)
                    }

                    Button("Done") { exitPlayer() }
                        .buttonStyle(.bordered)
                        .tint(theme.preset.highlight)
                }
            }
            .padding(24)
        }
    }

    private func exitPlayer() {
        vm?.prepareToClose()
        onClose()
        dismiss()
    }
}

private struct PersistentUIViewHost<ViewType: UIView>: UIViewRepresentable {
    let uiView: ViewType
    func makeUIView(context: Context) -> ViewType { uiView }
    func updateUIView(_ uiView: ViewType, context: Context) {}
}

private struct AirPlayRouteButton: UIViewRepresentable {
    let accent: Color
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(accent)
        picker.prioritizesVideoDevices = true
        return picker
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.activeTintColor = UIColor(accent)
    }
}
