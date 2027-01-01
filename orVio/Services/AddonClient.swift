import Foundation

/// Pure async/await client for the open Stremio Add-on Protocol.
/// Talks directly to user-installed add-on URLs — zero mandatory Stremio account or backend.
actor AddonClient {
    static let shared = AddonClient()

    private let session: URLSession
    private let decoder = JSONDecoder()

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 25
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 8
        self.session = URLSession(configuration: config)
    }

    // MARK: - Manifest

    func fetchManifest(from rawURL: String) async throws -> InstalledAddon {
        guard let url = InstalledAddon.normalizedManifestURL(from: rawURL) else {
            throw AddonError.invalidURL
        }
        let (data, response) = try await session.data(from: url)
        try validateHTTP(response)
        let manifest = try decoder.decode(AddonManifest.self, from: data)
        return InstalledAddon(
            transportURL: url.absoluteString,
            manifest: manifest,
            isEnabled: true,
            addedAt: Date()
        )
    }

    // MARK: - Catalog & Search

    private struct CatalogResponse: Decodable {
        var metas: [CatalogItem]?
    }

    func fetchCatalog(
        addon: InstalledAddon,
        type: String,
        catalogId: String,
        genre: String? = nil,
        search: String? = nil,
        skip: Int = 0
    ) async throws -> [CatalogItem] {
        var extras: [String] = []
        if let genre, !genre.isEmpty, genre != "All" {
            extras.append("genre=\(encodePathComponent(genre))")
        }
        if let search, !search.isEmpty {
            extras.append("search=\(encodePathComponent(search))")
        }
        if skip > 0 {
            extras.append("skip=\(skip)")
        }
        let path: String
        if extras.isEmpty {
            path = "\(addon.baseURL)/catalog/\(encodePathComponent(type))/\(encodePathComponent(catalogId)).json"
        } else {
            path = "\(addon.baseURL)/catalog/\(encodePathComponent(type))/\(encodePathComponent(catalogId))/\(extras.joined(separator: "&")).json"
        }
        guard let url = URL(string: path) else { throw AddonError.invalidURL }
        let (data, response) = try await session.data(from: url)
        try validateHTTP(response)
        return (try decoder.decode(CatalogResponse.self, from: data)).metas ?? []
    }

    func searchAll(addons: [InstalledAddon], query: String) async -> [CatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        var targets: [(InstalledAddon, AddonCatalogDescriptor)] = []
        for addon in addons where addon.isEnabled {
            for cat in addon.manifest.catalogs ?? [] where cat.supportsSearch {
                targets.append((addon, cat))
            }
        }
        if targets.isEmpty {
            targets = [(.defaultCinemeta, .init(type: "movie", id: "top")), (.defaultCinemeta, .init(type: "series", id: "top"))]
        }

        return await withTaskGroup(of: [CatalogItem].self) { group in
            for (addon, cat) in targets.prefix(6) {
                group.addTask {
                    (try? await self.fetchCatalog(
                        addon: addon,
                        type: cat.type,
                        catalogId: cat.id,
                        search: trimmed
                    )) ?? []
                }
            }
            var seen = Set<String>()
            var combined: [CatalogItem] = []
            for await items in group {
                for item in items where seen.insert(item.uniqueKey).inserted {
                    combined.append(item)
                }
            }
            return combined
        }
    }

    // MARK: - Meta

    private struct MetaResponse: Decodable {
        var meta: MetaDetail?
    }

    func fetchMeta(addons: [InstalledAddon], type: String, id: String) async throws -> MetaDetail {
        let candidates = addons.filter { $0.isEnabled && $0.manifest.supportsResource("meta", type: type, itemId: id) }
        let list = candidates.isEmpty ? [InstalledAddon.defaultCinemeta] : candidates

        var lastError: Error = AddonError.notFound
        for addon in list {
            let path = "\(addon.baseURL)/meta/\(encodePathComponent(type))/\(encodePathComponent(id)).json"
            guard let url = URL(string: path) else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                try validateHTTP(response)
                if let meta = try decoder.decode(MetaResponse.self, from: data).meta {
                    return meta
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - Streams (parallel fan-out across enabled stream add-ons)

    private struct RawStream: Decodable {
        var name: String?
        var title: String?
        var description: String?
        var url: String?
        var infoHash: String?
        var fileIdx: Int?
        var externalUrl: String?
        var behaviorHints: StreamBehaviorHints?
    }

    private struct StreamsResponse: Decodable {
        var streams: [RawStream]?
    }

    func fetchStreams(addons: [InstalledAddon], type: String, videoId: String) async -> [StreamSource] {
        let providers = addons.filter { $0.isEnabled && $0.manifest.supportsResource("stream", type: type, itemId: videoId) }
        guard !providers.isEmpty else { return [] }

        return await withTaskGroup(of: [StreamSource].self) { group in
            for addon in providers {
                group.addTask {
                    let path = "\(addon.baseURL)/stream/\(self.encodePathComponent(type))/\(self.encodePathComponent(videoId)).json"
                    guard let url = URL(string: path) else { return [] }
                    do {
                        let (data, response) = try await self.session.data(from: url)
                        try self.validateHTTP(response)
                        let raw = (try self.decoder.decode(StreamsResponse.self, from: data)).streams ?? []
                        return raw.enumerated().map { idx, s in
                            let displayTitle = s.title ?? s.description ?? s.name ?? "Stream \(idx + 1)"
                            return StreamSource(
                                id: "\(addon.manifest.id)-\(idx)-\((s.url ?? s.infoHash ?? displayTitle).hashValue)",
                                addonId: addon.manifest.id,
                                addonName: addon.manifest.name,
                                name: s.name ?? addon.manifest.name,
                                title: displayTitle,
                                url: s.url,
                                infoHash: s.infoHash,
                                fileIdx: s.fileIdx,
                                externalUrl: s.externalUrl,
                                sizeBytes: s.behaviorHints?.videoSize,
                                filename: s.behaviorHints?.filename
                            )
                        }
                    } catch {
                        return []
                    }
                }
            }
            var all: [StreamSource] = []
            var seen = Set<String>()
            for await batch in group {
                for s in batch where seen.insert(s.dedupKey).inserted {
                    all.append(s)
                }
            }
            return all
        }
    }

    // MARK: - Diagnostics (checks reachability of installed add-on manifests)

    func checkAddonHealth(addon: InstalledAddon) async -> (ok: Bool, latencyMs: Int, statusText: String) {
        guard let url = URL(string: addon.transportURL) else {
            return (false, 0, "Invalid URL")
        }
        let start = Date()
        do {
            let (_, resp) = try await session.data(from: url)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                return (true, ms, "OK (\(code))")
            }
            return (false, ms, "HTTP \(code)")
        } catch {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return (false, ms, error.localizedDescription)
        }
    }

    // MARK: - Subtitles

    private struct SubtitlesResponse: Decodable {
        var subtitles: [SubtitleTrack]?
    }

    func fetchSubtitles(addons: [InstalledAddon], type: String, videoId: String) async -> [SubtitleTrack] {
        let providers = addons.filter { $0.isEnabled && $0.manifest.supportsResource("subtitles", type: type, itemId: videoId) }
        guard !providers.isEmpty else { return [] }

        return await withTaskGroup(of: [SubtitleTrack].self) { group in
            for addon in providers {
                group.addTask {
                    let path = "\(addon.baseURL)/subtitles/\(self.encodePathComponent(type))/\(self.encodePathComponent(videoId)).json"
                    guard let url = URL(string: path) else { return [] }
                    do {
                        let (data, response) = try await self.session.data(from: url)
                        try self.validateHTTP(response)
                        return (try self.decoder.decode(SubtitlesResponse.self, from: data)).subtitles ?? []
                    } catch {
                        return []
                    }
                }
            }
            var seen = Set<String>()
            var out: [SubtitleTrack] = []
            for await batch in group {
                for sub in batch where seen.insert(sub.url).inserted {
                    out.append(sub)
                }
            }
            return out
        }
    }

    private nonisolated func validateHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            throw AddonError.httpError(http.statusCode)
        }
    }

    private nonisolated func encodePathComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/&=?+#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

enum AddonError: LocalizedError {
    case invalidURL
    case httpError(Int)
    case notFound

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid add-on URL."
        case .httpError(let code): return "Server returned HTTP \(code)."
        case .notFound: return "No metadata found for this title."
        }
    }
}
