import Foundation
import SwiftUI
import Observation
import AVFoundation

/// Single source of truth for orVio Beta 1.1.0 playback:
/// - Explicit validated `PlayerState` state machine (no conflicting booleans!)
/// - Holds persistent `VLCMediaEngine` / `AVPlayerEngine` host views so SwiftUI updates never recreate players
/// - Manages single cancellable auto-hide timer, seek rollback, external Arabic RTL subtitles,
///   automatic AVPlayer → VLC fallback, orientation state, and safe progress persistence.
@MainActor
@Observable
final class PlayerViewModel {
    // Public observable UI state
    private(set) var state: PlayerState = .idle
    private(set) var activeEngineKind: PlayerEngineKind = .vlc
    private(set) var hasRenderedFirstFrame = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double? = nil
    private(set) var bufferedTime: Double? = nil
    private(set) var videoInfo = PlayerVideoInfo()
    private(set) var audioTracks: [PlayerTrack] = []
    private(set) var embeddedSubtitleTracks: [PlayerTrack] = []
    private(set) var subtitleCues: [SubtitleCue] = []
    private(set) var activeExternalSubtitleId: String? = nil
    private(set) var isSwitchingSubtitle = false
    private(set) var subtitleError: String? = nil

    var controlsVisible = true
    var activeSheet: ActivePlayerSheet? = nil {
        didSet {
            if activeSheet != nil {
                cancelAutoHide()
                controlsVisible = true
            } else {
                scheduleAutoHideIfEligible()
            }
        }
    }
    var isScrubbing = false
    var speed: Float = 1.0
    var aspectMode: PlayerAspectMode = .fit
    var subtitleDelaySec: Double = 0
    var audioDelaySec: Double = 0
    var isLandscape = false

    enum ActivePlayerSheet: String, Identifiable {
        case audio
        case subtitles
        case advanced
        var id: String { rawValue }
    }

    // Persistent engine host views (never recreated during SwiftUI re-renders)
    let vlcEngine = VLCMediaEngine()
    let avEngine = AVPlayerEngine()

    private var activeEngine: (any PlayerEngineProtocol)? {
        activeEngineKind == .av ? avEngine : vlcEngine
    }

    var activeCapabilities: PlayerCapabilities {
        activeEngine?.capabilities ?? .vlc
    }

    let request: PlaybackRequest
    private let store: LocalStore
    private var hasStarted = false
    private var didFallbackToVLC = false
    private var isClosing = false
    private var hideTask: Task<Void, Never>?
    private var subtitleLoadTask: Task<Void, Never>?
    private var lastSavedAt: Double = 0
    private var lastKnownGoodTime: Double = 0
    private var containerSize: CGSize = .zero

    init(request: PlaybackRequest, store: LocalStore) {
        self.request = request
        self.store = store
        self.speed = store.defaultPlaybackSpeed
        self.subtitleDelaySec = store.subtitleStyle.delaySeconds
        self.audioDelaySec = store.subtitleStyle.audioDelaySeconds
        self.isLandscape = AppOrientationManager.shared.isCurrentlyLandscape
    }

    var currentSubtitleCue: SubtitleCue? {
        guard !subtitleCues.isEmpty else { return nil }
        let adjusted = currentTime - subtitleDelaySec
        return subtitleCues.first { adjusted >= $0.startSec && adjusted <= $0.endSec }
    }

    var shouldShowLoadingArtwork: Bool {
        !hasRenderedFirstFrame && !state.isFailure && !state.isCompleted
    }

    var shouldShowMidPlaybackBufferPill: Bool {
        guard hasRenderedFirstFrame && !state.isFailure && !state.isCompleted else { return false }
        if case .buffering = state { return true }
        if case .recovering = state { return true }
        return false
    }

    var isPlayButtonShowingPause: Bool {
        state.isActivelyPlaying
    }

    // MARK: - Lifecycle

    func startIfNeeded() {
        guard !hasStarted, !isClosing else { return }
        hasStarted = true
        state = .preparing
        controlsVisible = true
        configureAudioSession()

        // Seed videoInfo immediately from real parsed request hints (never fabricated)
        var initial = PlayerVideoInfo()
        if let q = request.qualityHint, !q.isEmpty { initial.resolutionText = q }
        if let vc = request.codecHint, !vc.isEmpty { initial.videoCodec = vc }
        if let ac = request.audioHint, !ac.isEmpty { initial.audioCodec = ac }
        if let ct = request.containerHint, !ct.isEmpty { initial.container = ct }
        videoInfo = initial

        state = .resolvingSource
        launchPreferredEngine()
    }

    func updateContainerSize(_ size: CGSize) {
        guard size.width > 1 && size.height > 1 else { return }
        containerSize = size
        isLandscape = size.width > size.height
        if aspectMode == .fill {
            activeEngine?.setAspectMode(aspectMode, containerSize: size)
        }
    }

    func prepareToClose() {
        guard !isClosing else { return }
        isClosing = true
        saveProgress(force: true)
        cancelAllTasks()
        vlcEngine.onEvent = nil
        avEngine.onEvent = nil
        vlcEngine.stop()
        avEngine.stop()
        AppOrientationManager.shared.restoreAfterPlayerDismiss(returnToPortrait: true)
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .inactive, .background:
            if isScrubbing {
                isScrubbing = false
                currentTime = lastKnownGoodTime
                if case .seeking(_, let resumeTo) = state {
                    state = (resumeTo == .playing) ? .playing : .paused
                }
            }
            if phase == .background {
                saveProgress(force: true)
            }
        case .active:
            isLandscape = AppOrientationManager.shared.isCurrentlyLandscape
            if state.allowsAutoHide && controlsVisible {
                scheduleAutoHideIfEligible()
            }
        @unknown default:
            break
        }
    }

    // MARK: - Engine Selection & Fallback

    private func launchPreferredEngine() {
        let ext = request.streamURL.pathExtension.lowercased()
        let isLikelyNative = ["mp4", "m4v", "mov", "m3u8"].contains(ext)

        switch store.playerEngine {
        case .vlc:
            activateEngine(.vlc, resumeFrom: request.startAtSec)
        case .avplayer:
            activateEngine(.av, resumeFrom: request.startAtSec)
        case .auto:
            activateEngine(isLikelyNative ? .av : .vlc, resumeFrom: request.startAtSec)
        }
    }

    func switchEngine(to target: PlayerEngineKind) {
        guard !isClosing else { return }
        let resume = currentTime > 5 ? currentTime : request.startAtSec
        didFallbackToVLC = (target == .vlc)
        activateEngine(target, resumeFrom: resume)
    }

    func retry() {
        guard !isClosing else { return }
        didFallbackToVLC = false
        let resume = currentTime > 5 ? currentTime : request.startAtSec
        activateEngine(activeEngineKind, resumeFrom: resume)
    }

    private func activateEngine(_ kind: PlayerEngineKind, resumeFrom startSec: Double) {
        cancelAutoHide()
        hasRenderedFirstFrame = false
        audioTracks = []
        embeddedSubtitleTracks = []
        bufferedTime = nil
        state = .connecting
        controlsVisible = true

        // Detach and stop BOTH engines first so zero stale events can arrive
        vlcEngine.onEvent = nil
        avEngine.onEvent = nil
        vlcEngine.stop()
        avEngine.stop()

        activeEngineKind = kind
        let engine: any PlayerEngineProtocol = (kind == .av) ? avEngine : vlcEngine
        engine.onEvent = { [weak self] event in
            self?.handleEngineEvent(event, from: kind)
        }
        engine.setAspectMode(aspectMode, containerSize: containerSize)
        engine.load(
            url: request.streamURL,
            startAtSec: startSec,
            rate: speed,
            cachingMs: store.bufferPreset.vlcCachingMs,
            hardwareDecoding: store.hardwareDecoding,
            preferredAudioLanguage: store.preferredAudioLanguage,
            preferredSubtitleLanguage: store.subtitleStyle.preferredLanguage
        )
        if subtitleDelaySec != 0 { engine.setSubtitleDelay(seconds: subtitleDelaySec) }
        if audioDelaySec != 0 && kind == .vlc { engine.setAudioDelay(seconds: audioDelaySec) }
    }

    private func handleEngineEvent(_ event: PlayerEngineEvent, from sourceKind: PlayerEngineKind) {
        guard !isClosing, sourceKind == activeEngineKind else { return }

        switch event {
        case .stateChanged(let engineState):
            guard !state.isFailure && !state.isCompleted else { return }
            switch engineState {
            case .connecting:
                if !hasRenderedFirstFrame { state = .connecting }
            case .loadingMetadata:
                if !hasRenderedFirstFrame { state = .loadingMetadata }
            case .buffering:
                if case .seeking = state { break }
                if !state.isPausedOrReady || !hasRenderedFirstFrame {
                    state = .buffering
                    cancelAutoHide()
                }
            case .ready:
                if !hasRenderedFirstFrame {
                    state = .ready
                }
            case .playing:
                if case .seeking = state { break }
                state = .playing
                if controlsVisible { scheduleAutoHideIfEligible() }
            case .paused:
                if case .seeking = state { break }
                state = .paused
                cancelAutoHide()
                controlsVisible = true
            }

        case .firstFrameRendered:
            if !hasRenderedFirstFrame {
                withAnimation(.easeOut(duration: 0.32)) {
                    hasRenderedFirstFrame = true
                }
                if controlsVisible && state.allowsAutoHide {
                    scheduleAutoHideIfEligible()
                }
            }

        case .progress(let cur, let dur, let buf):
            if !isScrubbing {
                if case .seeking = state {
                    // Wait until seek completion callback clears `.seeking`
                } else {
                    currentTime = cur
                    if cur > 0 { lastKnownGoodTime = cur }
                }
            }
            if let dur, dur > 0.5 { duration = dur }
            bufferedTime = buf
            saveProgress(force: false)

        case .tracksUpdated(let audio, let subs):
            audioTracks = audio
            embeddedSubtitleTracks = subs

        case .videoInfoUpdated(let info):
            var merged = videoInfo
            if let r = info.resolutionText { merged.resolutionText = r }
            if let w = info.width { merged.width = w }
            if let h = info.height { merged.height = h }
            if let vc = info.videoCodec { merged.videoCodec = vc }
            if let ac = info.audioCodec { merged.audioCodec = ac }
            if let ct = info.container { merged.container = ct }
            if let fps = info.fpsText { merged.fpsText = fps }
            videoInfo = merged

        case .playbackEnded:
            state = .completed
            cancelAutoHide()
            controlsVisible = true
            saveProgress(force: true)

        case .failed(let title, let message, let diagnostic):
            // Smart automatic fallback from AVPlayer → MobileVLCKit once
            if sourceKind == .av && !didFallbackToVLC {
                didFallbackToVLC = true
                state = .recovering(attempt: 1, reason: "Switching to VLC / FFmpeg")
                let resume = lastKnownGoodTime > 5 ? lastKnownGoodTime : request.startAtSec
                activateEngine(.vlc, resumeFrom: resume)
                return
            }
            cancelAutoHide()
            controlsVisible = true
            state = .failed(PlayerFailure(
                title: title,
                userMessage: message,
                diagnosticDetails: diagnostic,
                canRetry: true,
                suggestVLCFallback: sourceKind == .av
            ))
        }
    }

    // MARK: - User Interactions

    func toggleControlsVisibility() {
        withAnimation(.easeInOut(duration: 0.22)) {
            controlsVisible.toggle()
        }
        if controlsVisible {
            scheduleAutoHideIfEligible()
        } else {
            cancelAutoHide()
        }
    }

    func registerUserInteraction() {
        if !controlsVisible {
            withAnimation(.easeInOut(duration: 0.2)) {
                controlsVisible = true
            }
        }
        scheduleAutoHideIfEligible()
    }

    func replay() {
        registerUserInteraction()
        currentTime = 0
        lastKnownGoodTime = 0
        state = .playing
        activeEngine?.seek(to: 0, completion: nil)
        activeEngine?.play()
        scheduleAutoHideIfEligible()
    }

    func togglePlayPause() {
        registerUserInteraction()
        if case .completed = state {
            replay()
            return
        }
        if state.isActivelyPlaying {
            state = .paused
            activeEngine?.pause()
            cancelAutoHide()
            saveProgress(force: true)
        } else if state.canTogglePlay {
            state = .playing
            activeEngine?.play()
            scheduleAutoHideIfEligible()
        }
    }

    func beginScrubbing() {
        isScrubbing = true
        lastKnownGoodTime = currentTime
        cancelAutoHide()
    }

    func updateScrubbing(to seconds: Double) {
        currentTime = max(0, min(seconds, duration ?? seconds))
    }

    func endScrubbing(at seconds: Double) {
        isScrubbing = false
        seek(to: seconds)
    }

    func seek(by delta: Double) {
        registerUserInteraction()
        let base = currentTime
        let target: Double
        if let dur = duration, dur > 0 {
            target = max(0, min(base + delta, dur))
        } else {
            target = max(0, base + delta)
        }
        seek(to: target)
    }

    func seek(to seconds: Double) {
        guard let engine = activeEngine else { return }
        let restoreIntent: PlayerResumeIntent = state.isActivelyPlaying ? .playing : .paused
        let clamped = duration.map { max(0, min(seconds, $0)) } ?? max(0, seconds)
        let rollbackTime = lastKnownGoodTime

        cancelAutoHide()
        state = .seeking(targetSec: clamped, resumeTo: restoreIntent)
        currentTime = clamped

        engine.seek(to: clamped) { [weak self] ok in
            guard let self, !self.isClosing else { return }
            if !ok {
                self.currentTime = rollbackTime
            } else {
                self.lastKnownGoodTime = clamped
            }
            if case .seeking = self.state {
                self.state = (restoreIntent == .playing) ? .playing : .paused
            }
            self.scheduleAutoHideIfEligible()
        }
    }

    func cycleSpeed() {
        registerUserInteraction()
        let options: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]
        let idx = options.firstIndex(where: { abs($0 - speed) < 0.01 }) ?? 0
        setSpeed(options[(idx + 1) % options.count])
    }

    func setSpeed(_ newSpeed: Float) {
        speed = newSpeed
        activeEngine?.setRate(newSpeed)
        registerUserInteraction()
    }

    func setAspectMode(_ mode: PlayerAspectMode) {
        aspectMode = mode
        activeEngine?.setAspectMode(mode, containerSize: containerSize)
        registerUserInteraction()
    }

    func toggleOrientation() {
        registerUserInteraction()
        isLandscape = AppOrientationManager.shared.togglePlayerOrientation()
    }

    // MARK: - Audio & Subtitle Controls

    func selectAudioTrack(_ track: PlayerTrack) {
        registerUserInteraction()
        _ = activeEngine?.selectAudioTrack(id: track.id)
    }

    func selectEmbeddedSubtitle(_ track: PlayerTrack) {
        registerUserInteraction()
        subtitleLoadTask?.cancel()
        subtitleError = nil
        subtitleCues = []
        activeExternalSubtitleId = nil
        _ = activeEngine?.selectSubtitleTrack(id: track.id)
    }

    func turnSubtitlesOff() {
        registerUserInteraction()
        subtitleLoadTask?.cancel()
        subtitleError = nil
        subtitleCues = []
        activeExternalSubtitleId = nil
        activeEngine?.disableEmbeddedSubtitles()
    }

    func selectExternalSubtitle(_ sub: SubtitleTrack) {
        registerUserInteraction()
        subtitleLoadTask?.cancel()
        subtitleError = nil
        guard let url = URL(string: sub.url) else {
            subtitleError = "Invalid subtitle URL."
            return
        }
        isSwitchingSubtitle = true
        subtitleLoadTask = Task { [weak self] in
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard !Task.isCancelled else { return }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                let windowsArabic = String.Encoding(
                    rawValue: CFStringConvertEncodingToNSStringEncoding(
                        CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
                    )
                )
                let decoded = String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: windowsArabic)
                    ?? String(data: data, encoding: .isoLatin1)
                    ?? ""
                let cues = SubtitleParser.parse(decoded)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.isSwitchingSubtitle = false
                    if cues.isEmpty {
                        self.subtitleError = "Subtitle file contained no readable lines."
                    } else {
                        // Disable embedded subtitle so both never overlap!
                        self.activeEngine?.disableEmbeddedSubtitles()
                        self.subtitleCues = cues
                        self.activeExternalSubtitleId = sub.id
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.isSwitchingSubtitle = false
                    self.subtitleError = "Could not load subtitle file. Try another track."
                }
            }
        }
    }

    func setSubtitleDelay(_ seconds: Double) {
        subtitleDelaySec = seconds
        activeEngine?.setSubtitleDelay(seconds: seconds)
    }

    func setAudioDelay(_ seconds: Double) {
        audioDelaySec = seconds
        activeEngine?.setAudioDelay(seconds: seconds)
    }

    // MARK: - Auto-hide Timer (single cancellable task)

    private func scheduleAutoHideIfEligible() {
        cancelAutoHide()
        guard controlsVisible,
              !isScrubbing,
              activeSheet == nil,
              state.allowsAutoHide else { return }
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self,
                      !self.isScrubbing,
                      self.activeSheet == nil,
                      self.state.allowsAutoHide else { return }
                withAnimation(.easeInOut(duration: 0.28)) {
                    self.controlsVisible = false
                }
            }
        }
    }

    private func cancelAutoHide() {
        hideTask?.cancel()
        hideTask = nil
    }

    private func cancelAllTasks() {
        cancelAutoHide()
        subtitleLoadTask?.cancel()
        subtitleLoadTask = nil
    }

    // MARK: - Audio Session & Persistence

    private func configureAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func saveProgress(force: Bool) {
        guard currentTime > 10 else { return }
        if !force && !hasRenderedFirstFrame { return }
        if !force && abs(currentTime - lastSavedAt) < 5 { return }
        lastSavedAt = currentTime
        store.updateProgress(
            item: request.item,
            videoId: request.videoId,
            videoTitle: request.episodeTitle,
            positionSec: currentTime,
            durationSec: duration ?? 0
        )
    }
}
