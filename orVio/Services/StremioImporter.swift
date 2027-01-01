import Foundation

/// One-time local migration from Stremio into orVio's on-device database.
/// FIXED: Properly imports ALL Continue Watching items — including series
/// between episodes (where Stremio stores timeOffset = 0 with lastVideoId set!)
/// and always converts Stremio millisecond timestamps to seconds accurately.
///
/// Privacy guarantee: email, password, and authKey are NEVER stored on disk.
struct StremioImportResult: Sendable {
    var addons: [InstalledAddon]
    var library: [LibraryEntry]
    var skippedAddons: Int
    var continueCount: Int
    var watchlistCount: Int
    var watchedCount: Int
}

actor StremioImporter {
    static let shared = StremioImporter()
    private let apiBase = "https://api.strem.io/api"
    private let decoder = JSONDecoder()

    func importWithCredentials(email: String, password: String) async throws -> StremioImportResult {
        let authKey = try await login(email: email, password: password)
        return try await importWithAuthKey(authKey)
    }

    func importWithAuthKey(_ rawKey: String) async throws -> StremioImportResult {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ImportError.missingAuthKey }

        async let fetchedAddons = fetchAddons(authKey: key)
        async let fetchedLibrary = fetchLibrary(authKey: key)

        let (addonList, skipped) = try await fetchedAddons
        let libraryList = try await fetchedLibrary

        let cw = libraryList.filter(\.isInProgress).count
        let wl = libraryList.filter(\.inWatchlist).count
        let wd = libraryList.filter(\.isWatched).count

        return StremioImportResult(
            addons: addonList,
            library: libraryList,
            skippedAddons: skipped,
            continueCount: cw,
            watchlistCount: wl,
            watchedCount: wd
        )
    }

    private struct LoginResp: Decodable {
        struct Result: Decodable { var authKey: String? }
        struct APIErr: Decodable { var message: String? }
        var result: Result?
        var error: APIErr?
    }

    private func login(email: String, password: String) async throws -> String {
        let body: [String: Any] = [
            "type": "Login",
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "facebook": false
        ]
        let data = try await post(path: "/login", payload: body)
        let resp = try decoder.decode(LoginResp.self, from: data)
        if let msg = resp.error?.message, !msg.isEmpty {
            throw ImportError.serverMessage(msg)
        }
        guard let key = resp.result?.authKey, !key.isEmpty else {
            throw ImportError.invalidCredentials
        }
        return key
    }

    private struct AddonCollectionResp: Decodable {
        struct RawDescriptor: Decodable {
            var transportUrl: String?
            var manifest: AddonManifest?
        }
        struct Result: Decodable {
            var addons: [RawDescriptor]?
        }
        var result: Result?
    }

    private func fetchAddons(authKey: String) async throws -> ([InstalledAddon], Int) {
        let body: [String: Any] = [
            "type": "AddonCollectionGet",
            "authKey": authKey,
            "update": true
        ]
        let data = try await post(path: "/addonCollectionGet", payload: body)
        let resp = try decoder.decode(AddonCollectionResp.self, from: data)
        let raw = resp.result?.addons ?? []

        var out: [InstalledAddon] = []
        var skipped = 0
        for item in raw {
            guard let url = item.transportUrl, !url.isEmpty,
                  let manifest = item.manifest else {
                skipped += 1
                continue
            }
            out.append(InstalledAddon(
                transportURL: url,
                manifest: manifest,
                isEnabled: true,
                addedAt: Date()
            ))
        }
        return (out, skipped)
    }

    private struct DatastoreResp: Decodable {
        struct State: Decodable {
            var lastWatched: String?
            var timeOffset: Double?
            var duration: Double?
            var video_id: String?
            var flaggedWatched: Int?
            var timesWatched: Int?
            var overallTimeWatched: Double?
            var watched: String?
        }
        struct RawItem: Decodable {
            var _id: String?
            var name: String?
            var type: String?
            var poster: String?
            var background: String?
            var year: String?
            var removed: Bool?
            var temp: Bool?
            var _ctime: String?
            var _mtime: String?
            var state: State?
        }
        var result: [RawItem]?
    }

    private func fetchLibrary(authKey: String) async throws -> [LibraryEntry] {
        let body: [String: Any] = [
            "type": "DatastoreGet",
            "authKey": authKey,
            "collection": "libraryItem",
            "all": true
        ]
        let data = try await post(path: "/datastoreGet", payload: body)
        let resp = try decoder.decode(DatastoreResp.self, from: data)
        let items = resp.result ?? []

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoFallback = ISO8601DateFormatter()

        func parseDate(_ str: String?) -> Date? {
            guard let str, !str.isEmpty else { return nil }
            return iso.date(from: str) ?? isoFallback.date(from: str)
        }

        var result: [LibraryEntry] = []
        for raw in items {
            if raw.removed == true { continue }
            guard let id = raw._id, !id.isEmpty,
                  let type = raw.type, !type.isEmpty else { continue }
            let name = (raw.name?.isEmpty == false) ? raw.name! : id
            let state = raw.state

            // Stremio always stores timeOffset & duration in milliseconds
            let offsetSec = max(0, (state?.timeOffset ?? 0) / 1000.0)
            let durSec = max(0, (state?.duration ?? 0) / 1000.0)
            let lastWatched = parseDate(state?.lastWatched) ?? parseDate(raw._mtime)
            let added = parseDate(raw._ctime) ?? lastWatched ?? Date()
            let lastVid = state?.video_id

            let flagged = (state?.flaggedWatched ?? 0) > 0
            let completedMovie = (type == "movie") && (
                flagged || (state?.timesWatched ?? 0) > 0 || (durSec > 10 && offsetSec / durSec >= 0.90)
            )
            let isWatched = (type == "movie") ? completedMovie : flagged
            let inWatchlist = (raw.temp != true)

            // Format episode label nicely if video_id looks like "tt123456:2:5"
            var epLabel: String? = nil
            if let vid = lastVid, type == "series" || type == "anime" {
                let parts = vid.split(separator: ":")
                if parts.count >= 3, let s = Int(parts[parts.count - 2]), let e = Int(parts[parts.count - 1]) {
                    epLabel = "S\(s)E\(e)"
                }
            }

            // Include if watched/in-watchlist/has progress/has last episode
            let hasActivity = (offsetSec > 5) || (lastVid != nil) || ((state?.overallTimeWatched ?? 0) > 0)
            guard inWatchlist || isWatched || hasActivity else { continue }

            result.append(LibraryEntry(
                id: id,
                type: type,
                name: name,
                poster: raw.poster,
                background: raw.background,
                releaseInfo: raw.year,
                inWatchlist: inWatchlist,
                isFavorite: false,
                isWatched: isWatched,
                lastVideoId: lastVid,
                lastVideoTitle: epLabel,
                timeOffsetSec: offsetSec,
                durationSec: durSec,
                lastWatchedAt: lastWatched,
                addedAt: added
            ))
        }
        return result.sorted {
            ($0.lastWatchedAt ?? $0.addedAt) > ($1.lastWatchedAt ?? $1.addedAt)
        }
    }

    private func post(path: String, payload: [String: Any]) async throws -> Data {
        guard let url = URL(string: apiBase + path) else { throw ImportError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 25
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ImportError.httpError(http.statusCode)
        }
        return data
    }

    enum ImportError: LocalizedError {
        case invalidURL
        case missingAuthKey
        case invalidCredentials
        case httpError(Int)
        case serverMessage(String)

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid migration endpoint."
            case .missingAuthKey: return "Please enter your Stremio authKey."
            case .invalidCredentials: return "Invalid email or password."
            case .httpError(let code): return "Request failed (HTTP \(code))."
            case .serverMessage(let msg): return msg
            }
        }
    }
}
