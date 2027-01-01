import Foundation
import CoreGraphics

// MARK: - Explicit Player State Machine

enum PlayerEngineKind: String, CaseIterable, Identifiable, Sendable {
    case vlc = "VLC / FFmpeg"
    case av = "AVPlayer"

    var id: String { rawValue }
}

enum PlayerAspectMode: String, CaseIterable, Identifiable, Sendable {
    case fit = "Fit"
    case fill = "Fill"
    case widescreen = "16:9"
    case classic = "4:3"

    var id: String { rawValue }
}

struct PlayerFailure: Equatable, Sendable {
    let title: String
    let userMessage: String
    let diagnosticDetails: String
    let canRetry: Bool
    let suggestVLCFallback: Bool
}

enum PlayerResumeIntent: Equatable, Sendable {
    case playing
    case paused
}

enum PlayerState: Equatable, Sendable {
    case idle
    case preparing
    case resolvingSource
    case connecting
    case loadingMetadata
    case buffering
    case ready
    case playing
    case paused
    case seeking(targetSec: Double, resumeTo: PlayerResumeIntent)
    case recovering(attempt: Int, reason: String)
    case completed
    case failed(PlayerFailure)

    var statusLabel: String {
        switch self {
        case .idle:                   return "Idle"
        case .preparing:              return "Preparing video"
        case .resolvingSource:        return "Resolving source"
        case .connecting:             return "Connecting"
        case .loadingMetadata:        return "Loading metadata"
        case .buffering:              return "Buffering"
        case .ready:                  return "Starting playback"
        case .playing:                return "Playing"
        case .paused:                 return "Paused"
        case .seeking:                return "Seeking"
        case .recovering(_, let r):   return r
        case .completed:              return "Playback finished"
        case .failed(let f):          return f.title
        }
    }

    var statusSubtitle: String {
        switch self {
        case .idle:                 return "Waiting to start…"
        case .preparing:            return "Initializing the playback engine…"
        case .resolvingSource:      return "Preparing the selected stream…"
        case .connecting:           return "Establishing the playback connection…"
        case .loadingMetadata:      return "Reading stream duration and tracks…"
        case .buffering:            return "Waiting for playable media data…"
        case .ready:                return "Preparing the first rendered frame…"
        case .playing:              return ""
        case .paused:               return "Paused"
        case .seeking:              return "Jumping to requested position…"
        case .recovering(let a, _): return "Retrying connection (attempt \(a))…"
        case .completed:            return "Reached the end of this title."
        case .failed(let f):        return f.userMessage
        }
    }

    var isLoadingOrBuffering: Bool {
        switch self {
        case .preparing, .resolvingSource, .connecting, .loadingMetadata, .buffering, .ready, .recovering:
            return true
        default:
            return false
        }
    }

    var isActivelyPlaying: Bool {
        if case .playing = self { return true }
        if case .seeking(_, .playing) = self { return true }
        return false
    }

    var isPausedOrReady: Bool {
        switch self {
        case .paused, .ready: return true
        case .seeking(_, .paused): return true
        default: return false
        }
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var allowsAutoHide: Bool {
        if case .playing = self { return true }
        return false
    }

    var canTogglePlay: Bool {
        switch self {
        case .playing, .paused, .ready, .buffering, .seeking, .completed:
            return true
        default:
            return false
        }
    }
}

// MARK: - Unified Track & Media Metadata Models

struct PlayerTrack: Identifiable, Equatable, Sendable {
    let id: String
    let index: Int32
    let name: String
    let languageCode: String?
    let codec: String?
    let channels: String?
    let isSelected: Bool
    let isExternal: Bool
    let isRTL: Bool
}

struct PlayerCapabilities: Equatable, Sendable {
    let supportsAudioDelay: Bool
    let supportsSubtitleDelay: Bool
    let supportsEmbeddedAudioSelection: Bool
    let supportsEmbeddedSubtitleSelection: Bool
    let supportsPictureInPicture: Bool
    let supportsHardwareDecoding: Bool
    let supportsAspectCrop: Bool

    static let vlc = PlayerCapabilities(
        supportsAudioDelay: true,
        supportsSubtitleDelay: true,
        supportsEmbeddedAudioSelection: true,
        supportsEmbeddedSubtitleSelection: true,
        supportsPictureInPicture: false,
        supportsHardwareDecoding: true,
        supportsAspectCrop: true
    )

    static let av = PlayerCapabilities(
        supportsAudioDelay: false,
        supportsSubtitleDelay: true,
        supportsEmbeddedAudioSelection: true,
        supportsEmbeddedSubtitleSelection: true,
        supportsPictureInPicture: true,
        supportsHardwareDecoding: true,
        supportsAspectCrop: true
    )
}

struct PlayerVideoInfo: Equatable, Sendable {
    var resolutionText: String?
    var videoCodec: String?
    var audioCodec: String?
    var container: String?
    var fpsText: String?
    var width: Int?
    var height: Int?

    var hasAnyMetadata: Bool {
        resolutionText != nil || videoCodec != nil || audioCodec != nil || container != nil || fpsText != nil
    }
}

// MARK: - Engine Events & Protocol

enum PlayerEngineStateEvent: Sendable {
    case connecting
    case loadingMetadata
    case buffering
    case ready
    case playing
    case paused
}

enum PlayerEngineEvent: Sendable {
    case stateChanged(PlayerEngineStateEvent)
    case firstFrameRendered
    case progress(currentSec: Double, durationSec: Double?, bufferedSec: Double?)
    case tracksUpdated(audio: [PlayerTrack], subtitles: [PlayerTrack])
    case videoInfoUpdated(PlayerVideoInfo)
    case playbackEnded
    case failed(title: String, userMessage: String, diagnostic: String)
}

@MainActor
protocol PlayerEngineProtocol: AnyObject {
    var kind: PlayerEngineKind { get }
    var capabilities: PlayerCapabilities { get }
    var onEvent: ((PlayerEngineEvent) -> Void)? { get set }

    func load(
        url: URL,
        startAtSec: Double,
        rate: Float,
        cachingMs: Int32,
        hardwareDecoding: Bool,
        preferredAudioLanguage: String,
        preferredSubtitleLanguage: String
    )
    func play()
    func pause()
    func seek(to seconds: Double, completion: ((Bool) -> Void)?)
    func setRate(_ rate: Float)
    func setAspectMode(_ mode: PlayerAspectMode, containerSize: CGSize)
    func selectAudioTrack(id: String) -> Bool
    func selectSubtitleTrack(id: String) -> Bool
    func disableEmbeddedSubtitles()
    func setSubtitleDelay(seconds: Double)
    func setAudioDelay(seconds: Double)
    func stop()
}
