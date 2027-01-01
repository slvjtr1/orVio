import Foundation
import AVFoundation
import AVKit
import UIKit
import CoreMedia

/// Non-interactive UIKit container backed directly by AVPlayerLayer.
/// Guarantees zero hidden AVPlayerViewController gesture recognizers can ever intercept player controls.
final class AVPlayerLayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // Guaranteed by `layerClass` override above.
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = UIColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Video surface must NEVER intercept touches intended for SwiftUI overlay controls.
        nil
    }
}

/// Hardware-accelerated native AVPlayer engine with:
/// - Real first-frame detection via `AVPlayerLayer.isReadyForDisplay`
/// - Real buffered range reporting via `loadedTimeRanges`
/// - Real audio & legible (subtitle) track switching via `AVMediaSelectionGroup`
/// - Optional Picture in Picture via `AVPictureInPictureController`
/// - Strict session UUID guarding so stale KVO/notification callbacks cannot overwrite active playback
@MainActor
final class AVPlayerEngine: NSObject, PlayerEngineProtocol {
    let kind: PlayerEngineKind = .av
    let capabilities: PlayerCapabilities = .av
    let surfaceView = AVPlayerLayerContainerView()
    var onEvent: ((PlayerEngineEvent) -> Void)?

    private var player: AVPlayer?
    private var pipController: AVPictureInPictureController?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var readyForDisplayObservation: NSKeyValueObservation?
    private var loadedRangesObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var metadataTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    private var sessionId = UUID()
    private var didEmitFirstFrame = false
    private var didSeekInitial = false
    private var pendingStartSec: Double = 0
    private var desiredRate: Float = 1.0
    private var desiredPlaying = true
    private var preferredAudioLang = "eng"
    private var preferredSubLang = "ara"
    private var videoInfo = PlayerVideoInfo()

    private var audibleGroup: AVMediaSelectionGroup?
    private var legibleGroup: AVMediaSelectionGroup?
    private var audibleOptions: [String: AVMediaSelectionOption] = [:]
    private var legibleOptions: [String: AVMediaSelectionOption] = [:]

    override init() {
        super.init()
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pipController = AVPictureInPictureController(playerLayer: surfaceView.playerLayer)
        }
    }

    func load(
        url: URL,
        startAtSec: Double,
        rate: Float,
        cachingMs: Int32,
        hardwareDecoding: Bool,
        preferredAudioLanguage: String,
        preferredSubtitleLanguage: String
    ) {
        stop()
        let activeSession = UUID()
        sessionId = activeSession
        didEmitFirstFrame = false
        didSeekInitial = false
        pendingStartSec = startAtSec
        desiredRate = rate > 0 ? rate : 1.0
        desiredPlaying = true
        preferredAudioLang = preferredAudioLanguage.lowercased()
        preferredSubLang = preferredSubtitleLanguage.lowercased()
        videoInfo = PlayerVideoInfo(container: url.pathExtension.isEmpty ? nil : url.pathExtension.uppercased())

        onEvent?(.stateChanged(.connecting))

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = max(2.0, Double(cachingMs) / 1000.0 * 2.0)

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.allowsExternalPlayback = true
        avPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
        avPlayer.automaticallyWaitsToMinimizeStalling = true

        player = avPlayer
        surfaceView.playerLayer.player = avPlayer

        // Observe first rendered video frame cleanly
        readyForDisplayObservation = surfaceView.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in
                guard let self, self.sessionId == activeSession, !self.didEmitFirstFrame else { return }
                self.didEmitFirstFrame = true
                self.onEvent?(.firstFrameRendered)
            }
        }

        // Observe item status (metadata ready vs failure)
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                switch observed.status {
                case .unknown:
                    self.onEvent?(.stateChanged(.loadingMetadata))
                case .readyToPlay:
                    self.timeoutTask?.cancel()
                    self.onEvent?(.stateChanged(.ready))
                    self.emitProgress(item: observed, currentTime: observed.currentTime().seconds)
                    if !self.didSeekInitial && self.pendingStartSec > 5 {
                        self.didSeekInitial = true
                        self.seek(to: self.pendingStartSec, completion: nil)
                    }
                    self.loadTracksAndVideoInfo(for: asset, item: observed, session: activeSession)
                    if self.desiredPlaying {
                        avPlayer.playImmediately(atRate: self.desiredRate)
                    }
                case .failed:
                    self.timeoutTask?.cancel()
                    let err = observed.error
                    let diag = err.map { String(describing: $0) } ?? "AVPlayerItem status == .failed"
                    self.onEvent?(.failed(
                        title: "Playback Initialization Failed",
                        userMessage: "AVPlayer couldn't open this stream format or connection.",
                        diagnostic: diag
                    ))
                @unknown default:
                    break
                }
            }
        }

        // Observe real playback vs stalling/buffering vs pause state
        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                switch observed.timeControlStatus {
                case .playing:
                    self.timeoutTask?.cancel()
                    if !self.didEmitFirstFrame && self.surfaceView.playerLayer.isReadyForDisplay {
                        self.didEmitFirstFrame = true
                        self.onEvent?(.firstFrameRendered)
                    }
                    self.onEvent?(.stateChanged(.playing))
                case .waitingToPlayAtSpecifiedRate:
                    self.onEvent?(.stateChanged(.buffering))
                case .paused:
                    if observed.currentItem?.status == .readyToPlay {
                        self.onEvent?(.stateChanged(.paused))
                    }
                @unknown default:
                    break
                }
            }
        }

        // Observe real buffered progress
        loadedRangesObservation = item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                self.emitProgress(item: observed, currentTime: observed.currentTime().seconds)
            }
        }

        // Notifications for EOF, mid-stream failure, and stall
        let center = NotificationCenter.default
        endObserver = center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                self.onEvent?(.playbackEnded)
            }
        }

        failObserver = center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let err = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                self.onEvent?(.failed(
                    title: "Stream Interrupted",
                    userMessage: "The stream stopped unexpectedly during playback.",
                    diagnostic: err?.localizedDescription ?? "AVPlayerItemFailedToPlayToEndTime"
                ))
            }
        }

        stallObserver = center.addObserver(forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else { return }
                self.onEvent?(.stateChanged(.buffering))
            }
        }

        // Periodic time updates (0.5s interval, main queue)
        timeObserver = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
            queue: .main
        ) { [weak self] cmTime in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession,
                      let currentItem = self.player?.currentItem else { return }
                self.emitProgress(item: currentItem, currentTime: cmTime.seconds)
            }
        }

        // Startup connection timeout (20s)
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.sessionId == activeSession, !self.didEmitFirstFrame else { return }
                if self.player?.currentItem?.status != .readyToPlay {
                    self.onEvent?(.failed(
                        title: "Connection Timeout",
                        userMessage: "The stream took too long to respond.",
                        diagnostic: "AVPlayer startup timed out after 20s for \(url.host ?? "stream")"
                    ))
                }
            }
        }

        avPlayer.playImmediately(atRate: desiredRate)
    }

    func play() {
        desiredPlaying = true
        player?.playImmediately(atRate: desiredRate)
    }

    func pause() {
        desiredPlaying = false
        player?.pause()
    }

    func seek(to seconds: Double, completion: ((Bool) -> Void)?) {
        guard let player else {
            completion?(false)
            return
        }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let activeSession = sessionId
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self, self.sessionId == activeSession else {
                    completion?(false)
                    return
                }
                completion?(finished)
            }
        }
    }

    func setRate(_ rate: Float) {
        desiredRate = rate
        if desiredPlaying {
            player?.rate = rate
        }
    }

    func setAspectMode(_ mode: PlayerAspectMode, containerSize: CGSize) {
        switch mode {
        case .fill:
            surfaceView.playerLayer.videoGravity = .resizeAspectFill
        case .fit, .widescreen, .classic:
            surfaceView.playerLayer.videoGravity = .resizeAspect
        }
    }

    func selectAudioTrack(id: String) -> Bool {
        guard let item = player?.currentItem,
              let group = audibleGroup,
              let opt = audibleOptions[id] else { return false }
        item.select(opt, in: group)
        refreshSelectionSnapshot(item: item)
        return true
    }

    func selectSubtitleTrack(id: String) -> Bool {
        guard let item = player?.currentItem,
              let group = legibleGroup,
              let opt = legibleOptions[id] else { return false }
        item.select(opt, in: group)
        refreshSelectionSnapshot(item: item)
        return true
    }

    func disableEmbeddedSubtitles() {
        guard let item = player?.currentItem, let group = legibleGroup else { return }
        item.select(nil, in: group)
        refreshSelectionSnapshot(item: item)
    }

    func setSubtitleDelay(seconds: Double) {
        // AVPlayer applies delay to external custom subtitle overlay in PlayerViewModel.
    }

    func setAudioDelay(seconds: Double) {
        // Not supported by AVPlayer.
    }

    func stop() {
        sessionId = UUID()
        timeoutTask?.cancel()
        timeoutTask = nil
        metadataTask?.cancel()
        metadataTask = nil

        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        readyForDisplayObservation?.invalidate()
        readyForDisplayObservation = nil
        loadedRangesObservation?.invalidate()
        loadedRangesObservation = nil

        let center = NotificationCenter.default
        if let endObserver { center.removeObserver(endObserver); self.endObserver = nil }
        if let failObserver { center.removeObserver(failObserver); self.failObserver = nil }
        if let stallObserver { center.removeObserver(stallObserver); self.stallObserver = nil }

        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        surfaceView.playerLayer.player = nil

        audibleGroup = nil
        legibleGroup = nil
        audibleOptions.removeAll()
        legibleOptions.removeAll()
    }

    // MARK: - Helpers

    private func emitProgress(item: AVPlayerItem, currentTime: Double) {
        let safeCurrent = (currentTime.isFinite && currentTime >= 0) ? currentTime : 0
        let rawDur = item.duration.seconds
        let safeDur: Double? = (rawDur.isFinite && rawDur > 0.5) ? rawDur : nil
        let buffered: Double? = item.loadedTimeRanges.first.map { rangeVal in
            let r = rangeVal.timeRangeValue
            let end = CMTimeGetSeconds(CMTimeAdd(r.start, r.duration))
            return end.isFinite && end > 0 ? end : 0
        }
        onEvent?(.progress(currentSec: safeCurrent, durationSec: safeDur, bufferedSec: buffered))
    }

    private func loadTracksAndVideoInfo(for asset: AVURLAsset, item: AVPlayerItem, session: UUID) {
        metadataTask?.cancel()
        metadataTask = Task { [weak self] in
            // 1. Audio & Subtitle Media Selection Groups
            let loadedAudible = try? await asset.loadMediaSelectionGroup(for: .audible)
            let loadedLegible = try? await asset.loadMediaSelectionGroup(for: .legible)

            // 2. Real Video Track Resolution / Codec / FPS
            var info = PlayerVideoInfo(container: asset.url.pathExtension.isEmpty ? nil : asset.url.pathExtension.uppercased())
            if let vTrack = (try? await asset.loadTracks(withMediaType: .video))?.first {
                if let (natSize, transform, fps, fmts) = try? await vTrack.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions) {
                    let transformed = natSize.applying(transform)
                    let w = Int(abs(transformed.width).rounded())
                    let h = Int(abs(transformed.height).rounded())
                    if w > 0 && h > 0 {
                        info.width = w
                        info.height = h
                        info.resolutionText = "\(w)×\(h)"
                    }
                    if fps > 0 && fps.isFinite {
                        info.fpsText = String(format: "%.2f fps", fps)
                    }
                    if let desc = fmts.first {
                        info.videoCodec = Self.fourCCString(CMFormatDescriptionGetMediaSubType(desc))
                    }
                }
            }
            if let aTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first,
               let fmts = try? await aTrack.load(.formatDescriptions),
               let desc = fmts.first {
                info.audioCodec = Self.fourCCString(CMFormatDescriptionGetMediaSubType(desc))
            }

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.sessionId == session else { return }
                self.audibleGroup = loadedAudible
                self.legibleGroup = loadedLegible
                self.videoInfo = info
                self.onEvent?(.videoInfoUpdated(info))

                // Apply preferred audio language if a matching option exists
                if let grp = loadedAudible,
                   let match = grp.options.first(where: { Self.optionMatchesLanguage($0, code: self.preferredAudioLang) }) {
                    item.select(match, in: grp)
                }
                self.refreshSelectionSnapshot(item: item)
            }
        }
    }

    private func refreshSelectionSnapshot(item: AVPlayerItem) {
        let selection = item.currentMediaSelection

        var audioList: [PlayerTrack] = []
        audibleOptions.removeAll()
        if let grp = audibleGroup {
            let selectedOpt = selection.selectedMediaOption(in: grp)
            for (idx, opt) in grp.options.enumerated() {
                let id = "av-a-\(idx)"
                audibleOptions[id] = opt
                let lang = opt.extendedLanguageTag ?? opt.locale?.language.languageCode?.identifier
                audioList.append(PlayerTrack(
                    id: id,
                    index: Int32(idx),
                    name: opt.displayName,
                    languageCode: lang?.uppercased(),
                    codec: videoInfo.audioCodec,
                    channels: nil,
                    isSelected: opt == selectedOpt,
                    isExternal: false,
                    isRTL: false
                ))
            }
        }

        var subList: [PlayerTrack] = []
        legibleOptions.removeAll()
        if let grp = legibleGroup {
            let selectedOpt = selection.selectedMediaOption(in: grp)
            for (idx, opt) in grp.options.enumerated() {
                let id = "av-s-\(idx)"
                legibleOptions[id] = opt
                let lang = opt.extendedLanguageTag ?? opt.locale?.language.languageCode?.identifier
                let isRTL = lang?.lowercased().hasPrefix("ar") == true || opt.displayName.lowercased().contains("arabic")
                subList.append(PlayerTrack(
                    id: id,
                    index: Int32(idx),
                    name: opt.displayName,
                    languageCode: lang?.uppercased(),
                    codec: nil,
                    channels: nil,
                    isSelected: opt == selectedOpt,
                    isExternal: false,
                    isRTL: isRTL
                ))
            }
        }

        onEvent?(.tracksUpdated(audio: audioList, subtitles: subList))
    }

    private static func optionMatchesLanguage(_ opt: AVMediaSelectionOption, code: String) -> Bool {
        let tag = (opt.extendedLanguageTag ?? "").lowercased()
        let iso = (opt.locale?.language.languageCode?.identifier ?? "").lowercased()
        let map: [String: [String]] = [
            "ara": ["ar", "ara"],
            "eng": ["en", "eng"],
            "jpn": ["ja", "jpn"],
            "fre": ["fr", "fre", "fra"],
            "spa": ["es", "spa"]
        ]
        let candidates = map[code] ?? [code]
        return candidates.contains { tag.hasPrefix($0) || iso.hasPrefix($0) }
    }

    private static func fourCCString(_ code: FourCharCode) -> String? {
        switch code {
        case kCMVideoCodecType_HEVC: return "HEVC"
        case kCMVideoCodecType_H264: return "H.264"
        case kCMVideoCodecType_AV1:  return "AV1"
        case kAudioFormatMPEG4AAC:   return "AAC"
        case kAudioFormatAC3:        return "AC3"
        case kAudioFormatEnhancedAC3: return "EAC3"
        case kAudioFormatFLAC:       return "FLAC"
        case kAudioFormatOpus:       return "Opus"
        default:
            let chars: [CChar] = [
                CChar((code >> 24) & 0xFF),
                CChar((code >> 16) & 0xFF),
                CChar((code >> 8) & 0xFF),
                CChar(code & 0xFF),
                0
            ]
            let s = String(cString: chars).trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s.uppercased()
        }
    }
}
