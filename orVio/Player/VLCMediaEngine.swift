import Foundation
import UIKit
import MobileVLCKit

/// Non-interactive UIKit host for MobileVLCKit.
/// Disables hit-testing on itself AND on every OpenGL/Metal subview VLC inserts dynamically,
/// ensuring VLC can NEVER intercept touches intended for SwiftUI player controls.
final class VLCVideoHostView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        disableInteractionRecursively(subview)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for sub in subviews {
            disableInteractionRecursively(sub)
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Video drawable must NEVER capture touches meant for controls above it.
        nil
    }

    private func disableInteractionRecursively(_ view: UIView) {
        view.isUserInteractionEnabled = false
        view.gestureRecognizers?.forEach { $0.isEnabled = false }
        for child in view.subviews {
            disableInteractionRecursively(child)
        }
    }
}

/// MobileVLCKit 3.7.5 (FFmpeg) playback engine supporting MKV, MP4, AVI, TS, MOV, WebM,
/// HEVC, AV1, H.264, AC3, EAC3, DTS, DTS-HD, TrueHD, FLAC, Opus, ASS/SSA/PGS/VobSub, Arabic RTL.
/// Strict session UUID guarding prevents stale delegate callbacks from mutating active state.
@MainActor
final class VLCMediaEngine: NSObject, PlayerEngineProtocol, VLCMediaPlayerDelegate, VLCMediaDelegate {
    let kind: PlayerEngineKind = .vlc
    let capabilities: PlayerCapabilities = .vlc
    let surfaceView = VLCVideoHostView()
    var onEvent: ((PlayerEngineEvent) -> Void)?

    private let mediaPlayer = VLCMediaPlayer()
    private var activeMedia: VLCMedia?
    private var sessionId = UUID()
    private var didEmitFirstFrame = false
    private var didSeekInitial = false
    private var didApplyRate = false
    private var pendingStartSec: Double = 0
    private var desiredRate: Float = 1.0
    private var desiredSubtitleDelaySec: Double = 0
    private var desiredAudioDelaySec: Double = 0
    private var currentAspectMode: PlayerAspectMode = .fit
    private var lastContainerSize: CGSize = .zero
    private var preferredAudioLang = "eng"
    private var preferredSubLang = "ara"
    private var didApplyPreferredTracks = false

    private var timeoutTask: Task<Void, Never>?
    private var firstFrameFallbackTask: Task<Void, Never>?
    private var videoInfo = PlayerVideoInfo()

    override init() {
        super.init()
        mediaPlayer.delegate = self
        mediaPlayer.drawable = surfaceView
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
        didApplyRate = false
        didApplyPreferredTracks = false
        pendingStartSec = startAtSec
        desiredRate = rate > 0 ? rate : 1.0
        preferredAudioLang = preferredAudioLanguage.lowercased()
        preferredSubLang = preferredSubtitleLanguage.lowercased()
        videoInfo = PlayerVideoInfo(container: url.pathExtension.isEmpty ? nil : url.pathExtension.uppercased())

        mediaPlayer.drawable = surfaceView
        onEvent?(.stateChanged(.connecting))

        let media = VLCMedia(url: url)
        media.delegate = self
        media.addOption(":network-caching=\(cachingMs)")
        media.addOption(":live-caching=\(cachingMs)")
        media.addOption(":clock-jitter=0")
        media.addOption(":clock-synchro=0")
        if hardwareDecoding {
            media.addOption(":avcodec-hw=any")
        } else {
            media.addOption(":avcodec-hw=none")
        }

        activeMedia = media
        mediaPlayer.media = media
        mediaPlayer.play()

        // Startup connection timeout (25s for remote HTTP/MKV streams)
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.sessionId == activeSession, !self.didEmitFirstFrame else { return }
                let state = self.mediaPlayer.state
                if state != .playing && state != .paused {
                    self.onEvent?(.failed(
                        title: "Connection Timeout",
                        userMessage: "Unable to connect to this stream in time. Try another source or retry.",
                        diagnostic: "VLC startup timed out after 25s (state=\(state.rawValue))"
                    ))
                }
            }
        }
    }

    func play() {
        mediaPlayer.play()
    }

    func pause() {
        mediaPlayer.pause()
    }

    func seek(to seconds: Double, completion: ((Bool) -> Void)?) {
        guard mediaPlayer.media != nil, mediaPlayer.isSeekable else {
            completion?(false)
            return
        }
        let targetMs = max(0, seconds) * 1000.0
        mediaPlayer.time = VLCTime(number: NSNumber(value: targetMs))
        completion?(true)
    }

    func setRate(_ rate: Float) {
        desiredRate = rate
        mediaPlayer.rate = rate
    }

    func setAspectMode(_ mode: PlayerAspectMode, containerSize: CGSize) {
        currentAspectMode = mode
        if containerSize.width > 1 && containerSize.height > 1 {
            lastContainerSize = containerSize
        }
        mediaPlayer.scaleFactor = 0.0

        switch mode {
        case .fit:
            mediaPlayer.videoAspectRatio = nil
            mediaPlayer.videoCropGeometry = nil
        case .fill:
            mediaPlayer.videoAspectRatio = nil
            if lastContainerSize.width > 1 && lastContainerSize.height > 1 {
                let crop = "\(Int(lastContainerSize.width.rounded())):\(Int(lastContainerSize.height.rounded()))"
                crop.withCString { cStr in
                    mediaPlayer.videoCropGeometry = UnsafeMutablePointer(mutating: cStr)
                }
            } else {
                mediaPlayer.videoCropGeometry = nil
            }
        case .widescreen:
            mediaPlayer.videoCropGeometry = nil
            "16:9".withCString { cStr in
                mediaPlayer.videoAspectRatio = UnsafeMutablePointer(mutating: cStr)
            }
        case .classic:
            mediaPlayer.videoCropGeometry = nil
            "4:3".withCString { cStr in
                mediaPlayer.videoAspectRatio = UnsafeMutablePointer(mutating: cStr)
            }
        }
    }

    func selectAudioTrack(id: String) -> Bool {
        guard let idx = Int32(id) else { return false }
        mediaPlayer.currentAudioTrackIndex = idx
        emitTracks()
        return true
    }

    func selectSubtitleTrack(id: String) -> Bool {
        guard let idx = Int32(id) else { return false }
        mediaPlayer.currentVideoSubTitleIndex = idx
        emitTracks()
        return true
    }

    func disableEmbeddedSubtitles() {
        mediaPlayer.currentVideoSubTitleIndex = -1
        emitTracks()
    }

    func setSubtitleDelay(seconds: Double) {
        desiredSubtitleDelaySec = seconds
        mediaPlayer.currentVideoSubTitleDelay = Int(seconds * 1_000_000)
    }

    func setAudioDelay(seconds: Double) {
        desiredAudioDelaySec = seconds
        mediaPlayer.currentAudioPlaybackDelay = Int(seconds * 1_000_000)
    }

    func stop() {
        sessionId = UUID()
        timeoutTask?.cancel()
        timeoutTask = nil
        firstFrameFallbackTask?.cancel()
        firstFrameFallbackTask = nil

        activeMedia?.delegate = nil
        activeMedia = nil

        mediaPlayer.stop()
        mediaPlayer.media = nil
        mediaPlayer.videoAspectRatio = nil
        mediaPlayer.videoCropGeometry = nil
    }

    // MARK: - VLCMediaDelegate

    nonisolated func mediaDidFinishParsing(_ aMedia: VLCMedia) {
        let parsedId = ObjectIdentifier(aMedia)
        Task { @MainActor in
            guard let active = self.activeMedia, ObjectIdentifier(active) == parsedId else { return }
            self.extractVideoInfoFromMedia()
            self.emitTracks()
        }
    }

    // MARK: - VLCMediaPlayerDelegate

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        guard let player = aNotification.object as? VLCMediaPlayer else { return }
        let state = player.state
        let eventMediaId = player.media.map { ObjectIdentifier($0) }
        Task { @MainActor in
            guard let active = self.activeMedia, eventMediaId == ObjectIdentifier(active) else { return }
            self.handleStateChange(state)
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        guard let player = aNotification.object as? VLCMediaPlayer else { return }
        let eventMediaId = player.media.map { ObjectIdentifier($0) }
        Task { @MainActor in
            guard let active = self.activeMedia, eventMediaId == ObjectIdentifier(active) else { return }
            let curMs = Double(self.mediaPlayer.time.intValue)
            let durMs = Double(self.mediaPlayer.media?.length.intValue ?? 0)
            let curSec = max(0, curMs / 1000.0)
            let durSec: Double? = durMs > 500 ? (durMs / 1000.0) : nil

            if !self.didEmitFirstFrame && curSec > 0.04 && (self.mediaPlayer.hasVideoOut || self.mediaPlayer.videoSize != .zero) {
                self.markFirstFrameRendered()
            }
            self.onEvent?(.progress(currentSec: curSec, durationSec: durSec, bufferedSec: nil))
        }
    }

    // MARK: - Internal Event Handling

    private func handleStateChange(_ state: VLCMediaPlayerState) {
        guard activeMedia != nil else { return }

        switch state {
        case .opening:
            onEvent?(.stateChanged(.connecting))
        case .buffering:
            if mediaPlayer.isPlaying {
                onEvent?(.stateChanged(.buffering))
            } else {
                onEvent?(.stateChanged(.loadingMetadata))
            }
        case .playing:
            timeoutTask?.cancel()
            if !didApplyRate {
                didApplyRate = true
                if abs(desiredRate - 1.0) > 0.01 {
                    mediaPlayer.rate = desiredRate
                }
                if desiredSubtitleDelaySec != 0 {
                    mediaPlayer.currentVideoSubTitleDelay = Int(desiredSubtitleDelaySec * 1_000_000)
                }
                if desiredAudioDelaySec != 0 {
                    mediaPlayer.currentAudioPlaybackDelay = Int(desiredAudioDelaySec * 1_000_000)
                }
            }
            let durSec = Double(mediaPlayer.media?.length.intValue ?? 0) / 1000.0
            if !didSeekInitial && pendingStartSec > 5 && durSec > 10 {
                didSeekInitial = true
                seek(to: pendingStartSec, completion: nil)
            }
            if currentAspectMode != .fit {
                setAspectMode(currentAspectMode, containerSize: lastContainerSize)
            }
            extractVideoInfoFromMedia()
            emitTracks()
            applyPreferredTracksIfNeeded()

            if !didEmitFirstFrame {
                if mediaPlayer.hasVideoOut && mediaPlayer.videoSize != .zero && mediaPlayer.time.intValue > 40 {
                    markFirstFrameRendered()
                } else if firstFrameFallbackTask == nil {
                    let activeSession = sessionId
                    firstFrameFallbackTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(1600))
                        guard !Task.isCancelled else { return }
                        await MainActor.run {
                            guard let self, self.sessionId == activeSession, !self.didEmitFirstFrame, self.mediaPlayer.isPlaying else { return }
                            self.markFirstFrameRendered()
                        }
                    }
                }
            }
            onEvent?(.stateChanged(.playing))

        case .paused:
            onEvent?(.stateChanged(.paused))
        case .ended:
            timeoutTask?.cancel()
            onEvent?(.playbackEnded)
        case .error:
            timeoutTask?.cancel()
            onEvent?(.failed(
                title: "Playback Error",
                userMessage: "VLC / FFmpeg couldn't open this stream. The link may have expired or be unreachable.",
                diagnostic: "VLCMediaPlayerState.error"
            ))
        case .stopped, .esAdded:
            if state == .esAdded {
                extractVideoInfoFromMedia()
                emitTracks()
                applyPreferredTracksIfNeeded()
            }
        @unknown default:
            break
        }
    }

    private func markFirstFrameRendered() {
        guard !didEmitFirstFrame else { return }
        didEmitFirstFrame = true
        timeoutTask?.cancel()
        firstFrameFallbackTask?.cancel()
        firstFrameFallbackTask = nil
        extractVideoInfoFromMedia()
        onEvent?(.firstFrameRendered)
    }

    private func extractVideoInfoFromMedia() {
        var info = videoInfo
        let sz = mediaPlayer.videoSize
        if sz.width > 0 && sz.height > 0 {
            info.width = Int(sz.width)
            info.height = Int(sz.height)
            info.resolutionText = "\(Int(sz.width))×\(Int(sz.height))"
        }

        if let tracks = activeMedia?.tracksInformation as? [[String: Any]] {
            for dict in tracks {
                let type = dict[VLCMediaTracksInformationType] as? String
                if type == VLCMediaTracksInformationTypeVideo {
                    if let w = (dict[VLCMediaTracksInformationVideoWidth] as? NSNumber)?.intValue,
                       let h = (dict[VLCMediaTracksInformationVideoHeight] as? NSNumber)?.intValue,
                       w > 0 && h > 0 {
                        info.width = w
                        info.height = h
                        info.resolutionText = "\(w)×\(h)"
                    }
                    if let codec = (dict[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value {
                        info.videoCodec = Self.fourCCString(codec)
                    }
                } else if type == VLCMediaTracksInformationTypeAudio {
                    if info.audioCodec == nil,
                       let codec = (dict[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value {
                        info.audioCodec = Self.fourCCString(codec)
                    }
                }
            }
        }

        if info != videoInfo {
            videoInfo = info
            onEvent?(.videoInfoUpdated(info))
        }
    }

    private func emitTracks() {
        // Map parsed track metadata by VLC track id where available
        var metaById: [Int32: (lang: String?, codec: String?, channels: String?)] = [:]
        if let tracks = activeMedia?.tracksInformation as? [[String: Any]] {
            for dict in tracks {
                guard let idNum = dict[VLCMediaTracksInformationId] as? NSNumber else { continue }
                let lang = (dict[VLCMediaTracksInformationLanguage] as? String)?.uppercased()
                let codec = (dict[VLCMediaTracksInformationCodec] as? NSNumber).flatMap { Self.fourCCString($0.uint32Value) }
                let chNum = (dict[VLCMediaTracksInformationAudioChannelsNumber] as? NSNumber)?.intValue
                let chStr: String? = chNum.map { ch in
                    switch ch {
                    case 1: return "Mono"
                    case 2: return "2.0"
                    case 6: return "5.1"
                    case 8: return "7.1"
                    default: return "\(ch) ch"
                    }
                }
                metaById[idNum.int32Value] = (lang, codec, chStr)
            }
        }

        let aIdx = mediaPlayer.audioTrackIndexes as? [NSNumber] ?? []
        let aNames = mediaPlayer.audioTrackNames as? [String] ?? []
        let curA = mediaPlayer.currentAudioTrackIndex
        let audioList: [PlayerTrack] = zip(aIdx, aNames).compactMap { idNum, name in
            let idx = idNum.int32Value
            if idx == -1 { return nil }
            let extra = metaById[idx]
            return PlayerTrack(
                id: String(idx),
                index: idx,
                name: name,
                languageCode: extra?.lang,
                codec: extra?.codec,
                channels: extra?.channels,
                isSelected: idx == curA,
                isExternal: false,
                isRTL: false
            )
        }

        let sIdx = mediaPlayer.videoSubTitlesIndexes as? [NSNumber] ?? []
        let sNames = mediaPlayer.videoSubTitlesNames as? [String] ?? []
        let curS = mediaPlayer.currentVideoSubTitleIndex
        let subList: [PlayerTrack] = zip(sIdx, sNames).compactMap { idNum, name in
            let idx = idNum.int32Value
            if idx == -1 { return nil }
            let extra = metaById[idx]
            let isRTL = (extra?.lang?.lowercased().hasPrefix("ar") == true) || name.lowercased().contains("arabic")
            return PlayerTrack(
                id: String(idx),
                index: idx,
                name: name,
                languageCode: extra?.lang,
                codec: extra?.codec,
                channels: nil,
                isSelected: idx == curS,
                isExternal: false,
                isRTL: isRTL
            )
        }

        onEvent?(.tracksUpdated(audio: audioList, subtitles: subList))
    }

    private func applyPreferredTracksIfNeeded() {
        guard !didApplyPreferredTracks else { return }
        let aIdx = mediaPlayer.audioTrackIndexes as? [NSNumber] ?? []
        let aNames = mediaPlayer.audioTrackNames as? [String] ?? []
        guard !aIdx.isEmpty else { return }
        didApplyPreferredTracks = true

        let prefs: [String: [String]] = [
            "ara": ["arabic", "ara", "ar"],
            "eng": ["english", "eng", "en"],
            "jpn": ["japanese", "jpn", "ja"],
            "fre": ["french", "fre", "fra", "fr"],
            "spa": ["spanish", "spa", "es"]
        ]
        let audioTargets = prefs[preferredAudioLang] ?? [preferredAudioLang]
        for (idNum, name) in zip(aIdx, aNames) where idNum.int32Value != -1 {
            let low = name.lowercased()
            if audioTargets.contains(where: { low.contains($0) }) {
                mediaPlayer.currentAudioTrackIndex = idNum.int32Value
                break
            }
        }
    }

    private static func fourCCString(_ code: UInt32) -> String? {
        let b0 = UInt8(code & 0xFF)
        let b1 = UInt8((code >> 8) & 0xFF)
        let b2 = UInt8((code >> 16) & 0xFF)
        let b3 = UInt8((code >> 24) & 0xFF)
        let raw = String(bytes: [b0, b1, b2, b3], encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        switch raw {
        case "h264", "avc1": return "H.264"
        case "hevc", "hvc1", "hev1", "h265": return "HEVC"
        case "av01": return "AV1"
        case "mp4a", "aac ": return "AAC"
        case "a52 ", "ac3 ", "ac-3": return "AC3"
        case "eac3", "ec-3": return "EAC3"
        case "dts ": return "DTS"
        case "mlpa": return "TrueHD"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        default:
            return raw.isEmpty ? nil : raw.uppercased()
        }
    }
}
