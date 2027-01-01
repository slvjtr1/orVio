import Foundation
import Observation

/// 100% local, zero-cloud, lightweight JSON persistence store.
/// Writes asynchronously on a background queue with atomic replacement so the UI
/// thread never stalls even on older devices (iPhone 11 / 12 / 13).
@MainActor
@Observable
final class LocalStore {
    var addons: [InstalledAddon] = []
    var library: [LibraryEntry] = []
    var searchHistory: [String] = []

    // Playback, Optimization & Subtitles
    var autoResume: Bool {
        didSet { UserDefaults.standard.set(autoResume, forKey: "orvio.autoResume") }
    }
    var autoNextEpisode: Bool {
        didSet { UserDefaults.standard.set(autoNextEpisode, forKey: "orvio.autoNext") }
    }
    var defaultPlaybackSpeed: Float {
        didSet { UserDefaults.standard.set(defaultPlaybackSpeed, forKey: "orvio.speed") }
    }
    var preferredExternalPlayer: ExternalPlayerOption {
        didSet { UserDefaults.standard.set(preferredExternalPlayer.rawValue, forKey: "orvio.extPlayer") }
    }
    var playerEngine: PlayerEngineMode {
        didSet { UserDefaults.standard.set(playerEngine.rawValue, forKey: "orvio.engine") }
    }
    var hardwareDecoding: Bool {
        didSet { UserDefaults.standard.set(hardwareDecoding, forKey: "orvio.hwDecode") }
    }
    var batteryThermalSaver: Bool {
        didSet { UserDefaults.standard.set(batteryThermalSaver, forKey: "orvio.thermalSaver") }
    }
    var bufferPreset: BufferPreset {
        didSet { UserDefaults.standard.set(bufferPreset.rawValue, forKey: "orvio.bufferPreset") }
    }
    var subtitleStyle: SubtitleStyleSettings {
        didSet {
            if let data = try? JSONEncoder().encode(subtitleStyle) {
                UserDefaults.standard.set(data, forKey: "orvio.subtitleStyle")
            }
        }
    }
    var preferredAudioLanguage: String {
        didSet { UserDefaults.standard.set(preferredAudioLanguage, forKey: "orvio.audioLang") }
    }
    var seekDurationSec: Int {
        didSet { UserDefaults.standard.set(seekDurationSec, forKey: "orvio.seekSec") }
    }
    var appLanguage: AppLanguageOption {
        didSet { UserDefaults.standard.set(appLanguage.rawValue, forKey: "orvio.appLanguage") }
    }
    var enableDockCollapse: Bool {
        didSet { UserDefaults.standard.set(enableDockCollapse, forKey: "orvio.dockCollapse") }
    }
    var reduceAnimations: Bool {
        didSet { UserDefaults.standard.set(reduceAnimations, forKey: "orvio.reduceAnim") }
    }
    var contentPrefs: ContentDisplayPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(contentPrefs) {
                UserDefaults.standard.set(data, forKey: "orvio.contentPrefs")
            }
        }
    }
    var imageCacheLimitMB: Int {
        didSet {
            UserDefaults.standard.set(imageCacheLimitMB, forKey: "orvio.imgCacheMB")
            OrVioImageCache.shared.updateMemoryLimit(mb: imageCacheLimitMB)
        }
    }
    // Optional user-provided Trakt integration (retained unchanged)
    var traktClientId: String {
        didSet { UserDefaults.standard.set(traktClientId, forKey: "orvio.traktClientId") }
    }
    var traktAccessToken: String {
        didSet { UserDefaults.standard.set(traktAccessToken, forKey: "orvio.traktAccessToken") }
    }
    var traktScrobbleEnabled: Bool {
        didSet { UserDefaults.standard.set(traktScrobbleEnabled, forKey: "orvio.traktScrobble") }
    }

    private let dirURL: URL
    private let addonsURL: URL
    private let libraryURL: URL
    private let searchURL: URL
    private let ioQueue = DispatchQueue(label: "app.orvio.localstore", qos: .utility)

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.dirURL = base.appendingPathComponent("orVio", isDirectory: true)
        self.addonsURL = dirURL.appendingPathComponent("addons.json")
        self.libraryURL = dirURL.appendingPathComponent("library.json")
        self.searchURL = dirURL.appendingPathComponent("search_history.json")

        self.autoResume = UserDefaults.standard.object(forKey: "orvio.autoResume") as? Bool ?? true
        self.autoNextEpisode = UserDefaults.standard.object(forKey: "orvio.autoNext") as? Bool ?? true
        let savedSpeed = UserDefaults.standard.float(forKey: "orvio.speed")
        self.defaultPlaybackSpeed = savedSpeed > 0 ? savedSpeed : 1.0
        let savedExt = UserDefaults.standard.string(forKey: "orvio.extPlayer") ?? ""
        self.preferredExternalPlayer = ExternalPlayerOption(rawValue: savedExt) ?? .none
        let savedEng = UserDefaults.standard.string(forKey: "orvio.engine") ?? ""
        self.playerEngine = PlayerEngineMode(rawValue: savedEng) ?? .auto
        self.hardwareDecoding = UserDefaults.standard.object(forKey: "orvio.hwDecode") as? Bool ?? true
        self.batteryThermalSaver = UserDefaults.standard.object(forKey: "orvio.thermalSaver") as? Bool ?? true
        let savedBuf = UserDefaults.standard.string(forKey: "orvio.bufferPreset") ?? ""
        self.bufferPreset = BufferPreset(rawValue: savedBuf) ?? .balanced
        if let subData = UserDefaults.standard.data(forKey: "orvio.subtitleStyle"),
           let decoded = try? JSONDecoder().decode(SubtitleStyleSettings.self, from: subData) {
            self.subtitleStyle = decoded
        } else {
            self.subtitleStyle = SubtitleStyleSettings()
        }
        self.preferredAudioLanguage = UserDefaults.standard.string(forKey: "orvio.audioLang") ?? "eng"
        let savedSeek = UserDefaults.standard.integer(forKey: "orvio.seekSec")
        self.seekDurationSec = [5, 10, 15, 30].contains(savedSeek) ? savedSeek : 10
        let savedLang = UserDefaults.standard.string(forKey: "orvio.appLanguage") ?? ""
        self.appLanguage = AppLanguageOption(rawValue: savedLang) ?? .system
        self.enableDockCollapse = UserDefaults.standard.object(forKey: "orvio.dockCollapse") as? Bool ?? true
        self.reduceAnimations = UserDefaults.standard.object(forKey: "orvio.reduceAnim") as? Bool ?? false
        if let cpData = UserDefaults.standard.data(forKey: "orvio.contentPrefs"),
           let decoded = try? JSONDecoder().decode(ContentDisplayPreferences.self, from: cpData) {
            self.contentPrefs = decoded
        } else {
            self.contentPrefs = ContentDisplayPreferences()
        }
        let savedCacheMB = UserDefaults.standard.integer(forKey: "orvio.imgCacheMB")
        self.imageCacheLimitMB = [24, 48, 96].contains(savedCacheMB) ? savedCacheMB : 48
        self.traktClientId = UserDefaults.standard.string(forKey: "orvio.traktClientId") ?? ""
        self.traktAccessToken = UserDefaults.standard.string(forKey: "orvio.traktAccessToken") ?? ""
        self.traktScrobbleEnabled = UserDefaults.standard.object(forKey: "orvio.traktScrobble") as? Bool ?? true

        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        // Safe pre-1.0.0 migration backup (never deletes user data)
        let backupURL = dirURL.appendingPathComponent("library.backup.pre-1.0.json")
        if FileManager.default.fileExists(atPath: libraryURL.path),
           !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: libraryURL, to: backupURL)
        }
        loadAll()
        OrVioImageCache.shared.updateMemoryLimit(mb: imageCacheLimitMB)
    }

    private func loadAll() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: addonsURL),
           let decoded = try? decoder.decode([InstalledAddon].self, from: data),
           !decoded.isEmpty {
            self.addons = decoded
        } else {
            self.addons = [.defaultCinemeta]
            saveAddons()
        }

        if let data = try? Data(contentsOf: libraryURL),
           let decoded = try? decoder.decode([LibraryEntry].self, from: data) {
            self.library = decoded
        }

        if let data = try? Data(contentsOf: searchURL),
           let decoded = try? decoder.decode([String].self, from: data) {
            self.searchHistory = decoded
        }
    }

    private func saveJSON<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        ioQueue.async {
            guard let data = try? encoder.encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private func saveAddons() { saveJSON(addons, to: addonsURL) }
    private func saveLibrary() { saveJSON(library, to: libraryURL) }
    private func saveSearchHistory() { saveJSON(searchHistory, to: searchURL) }

    // MARK: - Add-ons

    var enabledAddons: [InstalledAddon] {
        addons.filter(\.isEnabled)
    }

    func upsertAddon(_ addon: InstalledAddon) {
        if let idx = addons.firstIndex(where: { $0.manifest.id == addon.manifest.id }) {
            addons[idx] = addon
        } else {
            addons.append(addon)
        }
        saveAddons()
    }

    func toggleAddon(id: String) {
        guard let idx = addons.firstIndex(where: { $0.manifest.id == id }) else { return }
        addons[idx].isEnabled.toggle()
        saveAddons()
    }

    func removeAddon(id: String) {
        addons.removeAll { $0.manifest.id == id }
        if addons.isEmpty { addons = [.defaultCinemeta] }
        saveAddons()
    }

    // MARK: - Computed Library Slices

    var continueWatching: [LibraryEntry] {
        library
            .filter(\.isInProgress)
            .sorted { ($0.lastWatchedAt ?? .distantPast) > ($1.lastWatchedAt ?? .distantPast) }
    }

    var watchlist: [LibraryEntry] {
        library
            .filter(\.inWatchlist)
            .sorted { $0.addedAt > $1.addedAt }
    }

    var favorites: [LibraryEntry] {
        library
            .filter(\.isFavorite)
            .sorted { $0.addedAt > $1.addedAt }
    }

    var watched: [LibraryEntry] {
        library
            .filter(\.isWatched)
            .sorted { ($0.lastWatchedAt ?? .distantPast) > ($1.lastWatchedAt ?? .distantPast) }
    }

    var recentlyWatched: [LibraryEntry] {
        library
            .filter { $0.lastWatchedAt != nil }
            .sorted { ($0.lastWatchedAt ?? .distantPast) > ($1.lastWatchedAt ?? .distantPast) }
    }

    func toggleEpisodeWatched(item: CatalogItem, episodeId: String) {
        let idx = ensureEntry(from: item)
        var set = Set(library[idx].watchedEpisodeIds ?? [])
        if set.contains(episodeId) {
            set.remove(episodeId)
        } else {
            set.insert(episodeId)
        }
        library[idx].watchedEpisodeIds = Array(set)
        library[idx].lastWatchedAt = Date()
        saveLibrary()
    }

    func isEpisodeWatched(itemId: String, type: String, episodeId: String) -> Bool {
        entry(for: itemId, type: type)?.watchedEpisodesSet.contains(episodeId) ?? false
    }

    func resetPreferencesOnly() {
        autoResume = true
        autoNextEpisode = true
        defaultPlaybackSpeed = 1.0
        preferredExternalPlayer = .none
        playerEngine = .auto
        hardwareDecoding = true
        batteryThermalSaver = true
        bufferPreset = .balanced
        subtitleStyle = SubtitleStyleSettings()
        preferredAudioLanguage = "eng"
        seekDurationSec = 10
        appLanguage = .system
        enableDockCollapse = true
        reduceAnimations = false
        contentPrefs = ContentDisplayPreferences()
        imageCacheLimitMB = 48
    }

    func libraryFileSizeBytes() -> Int64 {
        let urls = [addonsURL, libraryURL, searchURL]
        return urls.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    func entry(for id: String, type: String) -> LibraryEntry? {
        library.first { $0.id == id && $0.type == type }
    }

    private func ensureEntry(from item: CatalogItem) -> Int {
        if let idx = library.firstIndex(where: { $0.id == item.id && $0.type == item.type }) {
            if library[idx].poster == nil { library[idx].poster = item.poster }
            if library[idx].background == nil { library[idx].background = item.background }
            return idx
        }
        let fresh = LibraryEntry(
            id: item.id,
            type: item.type,
            name: item.name,
            poster: item.poster,
            background: item.background,
            releaseInfo: item.releaseInfo,
            inWatchlist: false,
            isFavorite: false,
            isWatched: false,
            lastVideoId: nil,
            lastVideoTitle: nil,
            timeOffsetSec: 0,
            durationSec: 0,
            lastWatchedAt: nil,
            addedAt: Date()
        )
        library.insert(fresh, at: 0)
        return 0
    }

    func toggleWatchlist(_ item: CatalogItem) {
        let idx = ensureEntry(from: item)
        library[idx].inWatchlist.toggle()
        cleanupIfEmpty(at: idx)
        saveLibrary()
    }

    func toggleFavorite(_ item: CatalogItem) {
        let idx = ensureEntry(from: item)
        library[idx].isFavorite.toggle()
        cleanupIfEmpty(at: idx)
        saveLibrary()
    }

    func toggleWatched(_ item: CatalogItem) {
        let idx = ensureEntry(from: item)
        library[idx].isWatched.toggle()
        if library[idx].isWatched {
            library[idx].lastWatchedAt = Date()
        }
        cleanupIfEmpty(at: idx)
        saveLibrary()
    }

    func removeFromLibrary(id: String, type: String) {
        library.removeAll { $0.id == id && $0.type == type }
        saveLibrary()
    }

    func updateProgress(
        item: CatalogItem,
        videoId: String,
        videoTitle: String?,
        positionSec: Double,
        durationSec: Double
    ) {
        let idx = ensureEntry(from: item)
        library[idx].lastVideoId = videoId
        library[idx].lastVideoTitle = videoTitle
        library[idx].timeOffsetSec = max(0, positionSec)
        if durationSec > 0 {
            library[idx].durationSec = durationSec
            if positionSec / durationSec >= 0.92 {
                library[idx].isWatched = true
            }
        }
        library[idx].lastWatchedAt = Date()
        saveLibrary()
    }

    private func cleanupIfEmpty(at idx: Int) {
        guard library.indices.contains(idx) else { return }
        let e = library[idx]
        if !e.inWatchlist && !e.isFavorite && !e.isWatched && e.timeOffsetSec <= 15 {
            library.remove(at: idx)
        }
    }

    // MARK: - Search History

    func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        searchHistory.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        searchHistory.insert(trimmed, at: 0)
        if searchHistory.count > 16 { searchHistory = Array(searchHistory.prefix(16)) }
        saveSearchHistory()
    }

    func clearSearchHistory() {
        searchHistory.removeAll()
        saveSearchHistory()
    }

    // MARK: - Bulk Local Merge (used by one-time Stremio Importer & JSON backup restore)

    func mergeImportedData(
        addons incomingAddons: [InstalledAddon],
        library incomingLibrary: [LibraryEntry],
        searchHistory incomingSearch: [String] = []
    ) -> (addonsAdded: Int, libraryAdded: Int, libraryUpdated: Int) {
        var addonsAdded = 0
        for addon in incomingAddons {
            if !addons.contains(where: { $0.manifest.id == addon.manifest.id }) {
                addons.append(addon)
                addonsAdded += 1
            }
        }

        var libAdded = 0
        var libUpdated = 0
        for item in incomingLibrary {
            if let idx = library.firstIndex(where: { $0.id == item.id && $0.type == item.type }) {
                var merged = library[idx]
                merged.inWatchlist = merged.inWatchlist || item.inWatchlist
                merged.isFavorite = merged.isFavorite || item.isFavorite
                merged.isWatched = merged.isWatched || item.isWatched
                if (item.lastWatchedAt ?? .distantPast) > (merged.lastWatchedAt ?? .distantPast) {
                    merged.lastWatchedAt = item.lastWatchedAt
                    merged.lastVideoId = item.lastVideoId ?? merged.lastVideoId
                    merged.lastVideoTitle = item.lastVideoTitle ?? merged.lastVideoTitle
                    if item.timeOffsetSec > 0 {
                        merged.timeOffsetSec = item.timeOffsetSec
                        merged.durationSec = max(merged.durationSec, item.durationSec)
                    }
                }
                if merged.poster == nil { merged.poster = item.poster }
                if merged.background == nil { merged.background = item.background }
                library[idx] = merged
                libUpdated += 1
            } else {
                library.append(item)
                libAdded += 1
            }
        }

        for q in incomingSearch where !searchHistory.contains(q) {
            searchHistory.append(q)
        }
        if searchHistory.count > 16 { searchHistory = Array(searchHistory.prefix(16)) }

        saveAddons()
        saveLibrary()
        saveSearchHistory()
        return (addonsAdded, libAdded, libUpdated)
    }

    // MARK: - Local JSON Backup Export / Import

    func exportBackupData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let bundle = OrVioBackup(
            addons: addons,
            library: library,
            searchHistory: searchHistory
        )
        return try encoder.encode(bundle)
    }

    func importBackupData(_ data: Data) throws -> (addonsAdded: Int, libraryAdded: Int, libraryUpdated: Int) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(OrVioBackup.self, from: data)
        return mergeImportedData(
            addons: backup.addons,
            library: backup.library,
            searchHistory: backup.searchHistory
        )
    }
}
