import Foundation

// MARK: - Add-on Protocol Models (100% open Stremio Add-on Protocol)

struct AddonCatalogDescriptor: Codable, Hashable, Identifiable, Sendable {
    var type: String
    var id: String
    var name: String?
    var extra: [AddonExtra]?

    var uniqueKey: String { "\(type):\(id)" }
    var displayName: String { name?.isEmpty == false ? name! : id.capitalized }

    var supportsSearch: Bool {
        extra?.contains(where: { $0.name == "search" }) ?? false
    }
    var genres: [String] {
        extra?.first(where: { $0.name == "genre" })?.options ?? []
    }
}

struct AddonExtra: Codable, Hashable, Sendable {
    var name: String
    var isRequired: Bool?
    var options: [String]?
}

struct AddonResourceDescriptor: Codable, Hashable, Sendable {
    var name: String
    var types: [String]?
    var idPrefixes: [String]?

    init(name: String, types: [String]? = nil, idPrefixes: [String]? = nil) {
        self.name = name
        self.types = types
        self.idPrefixes = idPrefixes
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer().decode(String.self) {
            self.name = single
            self.types = nil
            self.idPrefixes = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.types = try container.decodeIfPresent([String].self, forKey: .types)
        self.idPrefixes = try container.decodeIfPresent([String].self, forKey: .idPrefixes)
    }

    private enum CodingKeys: String, CodingKey {
        case name, types, idPrefixes
    }
}

struct AddonManifest: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var version: String
    var description: String?
    var logo: String?
    var background: String?
    var types: [String]
    var catalogs: [AddonCatalogDescriptor]?
    var resources: [AddonResourceDescriptor]?
    var idPrefixes: [String]?

    func supportsResource(_ resourceName: String, type: String, itemId: String? = nil) -> Bool {
        guard let resources else { return false }
        for res in resources where res.name == resourceName {
            let allowedTypes = res.types ?? types
            if !allowedTypes.isEmpty && !allowedTypes.contains(type) {
                continue
            }
            let prefixes = res.idPrefixes ?? idPrefixes ?? []
            if let itemId, !prefixes.isEmpty {
                if !prefixes.contains(where: { itemId.hasPrefix($0) }) {
                    continue
                }
            }
            return true
        }
        return false
    }
}

struct InstalledAddon: Codable, Hashable, Identifiable, Sendable {
    var id: String { manifest.id }
    var transportURL: String
    var manifest: AddonManifest
    var isEnabled: Bool
    var addedAt: Date

    var baseURL: String {
        var s = transportURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("stremio://") {
            s = "https://" + s.dropFirst("stremio://".count)
        }
        if s.hasSuffix("/manifest.json") {
            s = String(s.dropLast("/manifest.json".count))
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func normalizedManifestURL(from raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("stremio://") {
            s = "https://" + s.dropFirst("stremio://".count)
        } else if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "https://" + s
        }
        if !s.lowercased().contains("manifest.json") {
            while s.hasSuffix("/") { s.removeLast() }
            s += "/manifest.json"
        }
        return URL(string: s)
    }

    static let defaultCinemeta = InstalledAddon(
        transportURL: "https://v3-cinemeta.strem.io/manifest.json",
        manifest: AddonManifest(
            id: "com.linvo.cinemeta",
            name: "Cinemeta",
            version: "3.0.14",
            description: "Open community movie & series metadata catalog (no account required).",
            logo: nil,
            background: nil,
            types: ["movie", "series"],
            catalogs: [
                AddonCatalogDescriptor(type: "movie", id: "top", name: "Popular Movies", extra: [
                    AddonExtra(name: "search", isRequired: false, options: nil),
                    AddonExtra(name: "genre", isRequired: false, options: [
                        "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary",
                        "Drama", "Family", "Fantasy", "Horror", "Mystery", "Romance", "Sci-Fi", "Thriller"
                    ])
                ]),
                AddonCatalogDescriptor(type: "series", id: "top", name: "Popular Series", extra: [
                    AddonExtra(name: "search", isRequired: false, options: nil),
                    AddonExtra(name: "genre", isRequired: false, options: [
                        "Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary",
                        "Drama", "Family", "Fantasy", "Horror", "Mystery", "Romance", "Sci-Fi", "Thriller"
                    ])
                ]),
                AddonCatalogDescriptor(type: "movie", id: "year", name: "New Movies", extra: nil),
                AddonCatalogDescriptor(type: "series", id: "year", name: "New Series", extra: nil)
            ],
            resources: [
                AddonResourceDescriptor(name: "catalog"),
                AddonResourceDescriptor(name: "meta", types: ["movie", "series"], idPrefixes: ["tt"])
            ],
            idPrefixes: ["tt"]
        ),
        isEnabled: true,
        addedAt: Date()
    )
}

// MARK: - Catalog & Meta Models

struct CatalogItem: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var logo: String?
    var description: String?
    var releaseInfo: String?
    var genres: [String]?
    var runtime: String?
    var imdbRating: String?

    var yearText: String? {
        guard let r = releaseInfo, !r.isEmpty else { return nil }
        return String(r.prefix(9))
    }

    var uniqueKey: String { "\(type):\(id)" }
}

struct VideoEpisode: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String?
    var season: Int?
    var episode: Int?
    var overview: String?
    var thumbnail: String?
    var released: String?

    var displayTitle: String {
        let base = (title?.isEmpty == false) ? title! : "Episode \(episode ?? 0)"
        if let s = season, let e = episode {
            return "S\(s)E\(e) · \(base)"
        }
        return base
    }
}

struct MetaDetail: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var logo: String?
    var description: String?
    var releaseInfo: String?
    var runtime: String?
    var genres: [String]?
    var cast: [String]?
    var director: [String]?
    var imdbRating: String?
    var videos: [VideoEpisode]?

    func toCatalogItem() -> CatalogItem {
        CatalogItem(
            id: id,
            type: type,
            name: name,
            poster: poster,
            background: background,
            logo: logo,
            description: description,
            releaseInfo: releaseInfo,
            genres: genres,
            runtime: runtime,
            imdbRating: imdbRating
        )
    }

    var sortedSeasons: [Int] {
        guard let videos else { return [] }
        let s = Set(videos.compactMap(\.season).filter { $0 >= 0 })
        return s.sorted()
    }

    func episodes(for season: Int) -> [VideoEpisode] {
        guard let videos else { return [] }
        return videos
            .filter { ($0.season ?? 0) == season }
            .sorted { ($0.episode ?? 0) < ($1.episode ?? 0) }
    }
}

// MARK: - Stream & Subtitle Models

struct StreamBehaviorHints: Codable, Hashable, Sendable {
    var bingeGroup: String?
    var videoSize: Int64?
    var filename: String?
    var notWebReady: Bool?
}

struct StreamSource: Hashable, Identifiable, Sendable {
    var id: String
    var addonId: String
    var addonName: String
    var name: String
    var title: String
    var url: String?
    var infoHash: String?
    var fileIdx: Int?
    var externalUrl: String?
    var sizeBytes: Int64?
    var filename: String?

    var isDirectPlayable: Bool {
        guard let u = url, let parsed = URL(string: u),
              let scheme = parsed.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    var resolutionBadge: String? {
        let hay = (name + " " + title + " " + (filename ?? "")).lowercased()
        if hay.contains("2160p") || hay.contains("4k") || hay.contains("uhd") { return "4K" }
        if hay.contains("1080p") || hay.contains("fhd") { return "1080p" }
        if hay.contains("720p") || hay.contains(" hd ") { return "720p" }
        if hay.contains("480p") { return "480p" }
        return nil
    }

    var resolutionRank: Int {
        switch resolutionBadge {
        case "4K": return 4
        case "1080p": return 3
        case "720p": return 2
        case "480p": return 1
        default: return 0
        }
    }

    var hdrBadge: String? {
        let hay = (name + " " + title).lowercased()
        if hay.contains("dolby vision") || hay.contains("dovi") || hay.contains(" dv ") { return "DV" }
        if hay.contains("hdr10+") { return "HDR10+" }
        if hay.contains("hdr10") || hay.contains("hdr") { return "HDR" }
        return nil
    }

    var codecBadge: String? {
        let hay = (name + " " + title).lowercased()
        if hay.contains("hevc") || hay.contains("h265") || hay.contains("x265") { return "HEVC" }
        if hay.contains("av1") { return "AV1" }
        if hay.contains("h264") || hay.contains("x264") || hay.contains("avc") { return "H.264" }
        return nil
    }

    var audioCodecBadge: String? {
        let hay = (name + " " + title + " " + (filename ?? "")).lowercased()
        if hay.contains("truehd") { return "TrueHD" }
        if hay.contains("dts-hd") || hay.contains("dtshd") || hay.contains("dts:x") { return "DTS-HD" }
        if hay.contains("dts") { return "DTS" }
        if hay.contains("eac3") || hay.contains("dd+") || hay.contains("ddp") || hay.contains("atmos") { return "EAC3" }
        if hay.contains("ac3") || hay.contains("dd5") { return "AC3" }
        if hay.contains("flac") { return "FLAC" }
        if hay.contains("opus") { return "Opus" }
        if hay.contains("aac") { return "AAC" }
        return nil
    }

    var containerBadge: String? {
        let hay = ((filename ?? "") + " " + (url ?? "")).lowercased()
        if hay.contains(".mkv") { return "MKV" }
        if hay.contains(".mp4") || hay.contains(".m4v") { return "MP4" }
        if hay.contains(".m3u8") { return "HLS" }
        if hay.contains(".avi") { return "AVI" }
        if hay.contains(".webm") { return "WebM" }
        if hay.contains(".ts") { return "TS" }
        return nil
    }

    var languageBadge: String? {
        let hay = (name + " " + title).lowercased()
        if hay.contains("arabic") || hay.contains("🇸🇦") || hay.contains(" ara ") { return "AR" }
        if hay.contains("multi") { return "MULTI" }
        if hay.contains("english") || hay.contains(" eng ") || hay.contains("🇬🇧") || hay.contains("🇺🇸") { return "EN" }
        if hay.contains("french") || hay.contains(" fre ") || hay.contains("🇫🇷") { return "FR" }
        if hay.contains("spanish") || hay.contains(" spa ") || hay.contains("🇪🇸") { return "ES" }
        if hay.contains("japanese") || hay.contains(" jpn ") || hay.contains("🇯🇵") { return "JP" }
        return nil
    }

    var dedupKey: String {
        if let u = url, !u.isEmpty { return "u:\(u.lowercased())" }
        if let h = infoHash, !h.isEmpty { return "h:\(h.lowercased()):\(fileIdx ?? 0)" }
        return "t:\(addonId):\(name):\(title)"
    }

    var formattedSize: String? {
        guard let bytes = sizeBytes, bytes > 0 else { return nil }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

struct SubtitleTrack: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var url: String
    var lang: String
}

// MARK: - Local Library & Watch Progress (100% on-device)

struct LibraryEntry: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var releaseInfo: String?
    var inWatchlist: Bool
    var isFavorite: Bool
    var isWatched: Bool
    var lastVideoId: String?
    var lastVideoTitle: String?
    var timeOffsetSec: Double
    var durationSec: Double
    var lastWatchedAt: Date?
    var addedAt: Date
    /// Backward-compatible per-episode watched tracking (Beta 1.0.0)
    var watchedEpisodeIds: [String]?
    /// Optional local taste rating: 1 = Not for me, 2 = Like, 3 = Love (orVio 2.0.0)
    var tasteMark: Int?

    var progressFraction: Double {
        guard durationSec > 1 else { return 0 }
        return min(max(timeOffsetSec / durationSec, 0), 1)
    }

    var isInProgress: Bool {
        if isWatched { return false }
        if timeOffsetSec > 10 && (durationSec <= 1 || progressFraction < 0.92) { return true }
        // Series between episodes still belong in Continue Watching!
        if (type == "series" || type == "anime") && lastVideoId != nil && !lastVideoId!.isEmpty {
            return true
        }
        return false
    }

    var uniqueKey: String { "\(type):\(id)" }
    var watchedEpisodesSet: Set<String> { Set(watchedEpisodeIds ?? []) }
    var resolvedTasteMark: TasteMark { TasteMark(rawValue: tasteMark ?? 0) ?? .none }
}

// MARK: - Local Taste Marks (orVio 2.0.0 — 100% on-device)

enum TasteMark: Int, CaseIterable, Identifiable, Codable, Sendable {
    case none = 0
    case notForMe = 1
    case like = 2
    case love = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none:     return "Rate"
        case .notForMe: return "Not for me"
        case .like:     return "Like"
        case .love:     return "Love"
        }
    }

    var icon: String {
        switch self {
        case .none:     return "hand.thumbsup"
        case .notForMe: return "hand.thumbsdown.fill"
        case .like:     return "hand.thumbsup.fill"
        case .love:     return "sparkles"
        }
    }
}

// MARK: - Per-Title Audio / Subtitle Memory (orVio 2.0.0)

struct PerTitlePlaybackPref: Codable, Hashable, Sendable {
    var audioLanguage: String?
    var subtitleLanguage: String?
    var updatedAt: Date = Date()
}

// MARK: - Smart Stream Scoring Preferences (orVio 2.0.0)

enum PreferredQualityCap: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto (Best)"
    case uhd4k = "Up to 4K"
    case fhd1080 = "Up to 1080p"
    case hd720 = "Up to 720p"

    var id: String { rawValue }

    var maxRank: Int {
        switch self {
        case .auto, .uhd4k: return 0
        case .fhd1080:      return 3
        case .hd720:        return 2
        }
    }
}

enum HDRPreference: String, CaseIterable, Identifiable, Sendable {
    case allowHDR = "Allow HDR / DV"
    case sdrOnly = "Prefer SDR"

    var id: String { rawValue }
}

// MARK: - Offline Direct Downloads (orVio 2.0.0)

enum DownloadState: String, Codable, Sendable {
    case downloading
    case paused
    case completed
    case failed
}

struct DownloadItem: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var item: CatalogItem
    var videoId: String
    var episodeTitle: String?
    var sourceURL: String
    var localFilename: String
    var qualityHint: String?
    var state: DownloadState
    var bytesWritten: Int64
    var totalBytes: Int64
    var bytesPerSecond: Int64
    var createdAt: Date
    var errorMessage: String?

    var progressFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(bytesWritten) / Double(totalBytes), 0), 1)
    }

    var formattedProgress: String {
        let fmt = ByteCountFormatter()
        fmt.allowedUnits = [.useGB, .useMB]
        fmt.countStyle = .file
        if totalBytes > 0 {
            return "\(fmt.string(fromByteCount: bytesWritten)) / \(fmt.string(fromByteCount: totalBytes))"
        }
        return fmt.string(fromByteCount: bytesWritten)
    }

    var formattedSpeed: String? {
        guard state == .downloading && bytesPerSecond > 0 else { return nil }
        let fmt = ByteCountFormatter()
        fmt.allowedUnits = [.useMB, .useKB]
        fmt.countStyle = .file
        return "\(fmt.string(fromByteCount: bytesPerSecond))/s"
    }
}

// MARK: - Calendar Item (real metadata only — zero fabricated dates)

struct CalendarReleaseItem: Identifiable, Hashable, Sendable {
    var id: String
    var parentItem: CatalogItem
    var episodeTitle: String?
    var releaseDate: Date
    var isUpcoming: Bool
    var type: String

    var dayKey: Date {
        Calendar.current.startOfDay(for: releaseDate)
    }
}

// MARK: - Catalog Reference (used by Home rows & See All destination)

struct CatalogReference: Hashable, Identifiable, Sendable {
    var id: String { "\(addonId):\(type):\(catalogId):\(genre ?? "")" }
    var title: String
    var subtitle: String?
    var addonId: String
    var type: String
    var catalogId: String
    var genre: String?
}

// MARK: - Sort Options

enum CatalogSortOption: String, CaseIterable, Identifiable, Sendable {
    case defaultOrder = "Default"
    case titleAsc = "Title (A–Z)"
    case yearNewest = "Year (Newest)"
    case ratingHigh = "Rating (Highest)"

    var id: String { rawValue }
}

enum LibrarySortOption: String, CaseIterable, Identifiable, Sendable {
    case recent = "Recently Updated"
    case titleAsc = "Title (A–Z)"
    case yearNewest = "Year (Newest)"
    case progressHigh = "Progress"

    var id: String { rawValue }
}

enum AppLanguageOption: String, CaseIterable, Identifiable, Sendable {
    case system = "System Default"
    case english = "English"
    case arabic = "العربية (RTL)"

    var id: String { rawValue }

    var localeIdentifier: String? {
        switch self {
        case .system: return nil
        case .english: return "en"
        case .arabic: return "ar"
        }
    }
}

// MARK: - Local Backup Bundle

struct OrVioBackup: Codable, Sendable {
    var schemaVersion: Int = 1
    var exportedAt: Date = Date()
    var addons: [InstalledAddon]
    var library: [LibraryEntry]
    var searchHistory: [String]
}

// MARK: - Playback Preferences

enum PlayerEngineMode: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto (Smart)"
    case vlc = "VLC / FFmpeg (All Codecs)"
    case avplayer = "AVPlayer (Lowest Power)"

    var id: String { rawValue }
}

enum BufferPreset: String, CaseIterable, Identifiable, Sendable {
    case fast = "Fast Start"
    case balanced = "Balanced"
    case stable = "High Stability"

    var id: String { rawValue }

    var vlcCachingMs: Int32 {
        switch self {
        case .fast: return 1000
        case .balanced: return 2500
        case .stable: return 5000
        }
    }
}

enum SubtitleColorOption: String, CaseIterable, Identifiable, Sendable {
    case white = "White"
    case yellow = "Yellow"
    case cyan = "Cyan"
    case softGray = "Soft Gray"

    var id: String { rawValue }

    var hex: UInt32 {
        switch self {
        case .white: return 0xFFFFFF
        case .yellow: return 0xFDE047
        case .cyan: return 0x67E8F9
        case .softGray: return 0xD4D4D8
        }
    }
}

struct SubtitleStyleSettings: Codable, Hashable, Sendable {
    var fontScale: Double = 1.0          // 0.6 ... 3.0
    var colorOption: String = SubtitleColorOption.white.rawValue
    var backgroundOpacity: Double = 0.55 // 0.0 ... 0.9
    var bottomOffset: Double = 28        // pt above bottom edge
    var delaySeconds: Double = 0.0       // -10.0 ... +10.0
    var audioDelaySeconds: Double = 0.0  // -5.0 ... +5.0
    var preferredLanguage: String = "ara"
    var boldText: Bool = true
}

struct ContentDisplayPreferences: Codable, Hashable, Sendable {
    var showCardYear: Bool = true
    var showCardType: Bool = true
    var showCardWatchedBadge: Bool = true
    var compactCards: Bool = false
    var showAnimeRow: Bool = true
    var showGenreRows: Bool = true
    var showRecentlyWatchedRow: Bool = true
    var defaultCatalogSort: String = CatalogSortOption.defaultOrder.rawValue
}

enum ExternalPlayerOption: String, CaseIterable, Identifiable, Sendable {
    case none = "Built-in Player"
    case infuse = "Infuse"
    case vlc = "VLC"
    case outplayer = "Outplayer"
    case vidhub = "VidHub"
    case nplayer = "nPlayer"

    var id: String { rawValue }

    func deepLink(for streamURL: URL) -> URL? {
        let encoded = streamURL.absoluteString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? streamURL.absoluteString
        switch self {
        case .none: return nil
        case .infuse: return URL(string: "infuse://x-callback-url/play?url=\(encoded)")
        case .vlc: return URL(string: "vlc-x-callback://x-callback-url/stream?url=\(encoded)")
        case .outplayer: return URL(string: "outplayer://\(streamURL.absoluteString)")
        case .vidhub: return URL(string: "open-vidhub://x-callback-url/open?url=\(encoded)")
        case .nplayer: return URL(string: "nplayer-\(streamURL.absoluteString)")
        }
    }
}
