import Foundation
import Observation

/// Native offline direct-link download manager backed by `URLSessionDownloadTask`.
/// Stores completed videos inside `Documents/orVioDownloads/` so they are visible in the iOS
/// Files app and playable immediately offline via `file://` URLs with zero external binaries.
@MainActor
@Observable
final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    private(set) var items: [DownloadItem] = []

    private let downloadsDir: URL
    private let metadataURL: URL
    private var session: URLSession!
    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var taskIdToItemId: [Int: String] = [:]
    private var resumeDataStore: [String: Data] = [:]
    private var speedSnapshots: [String: (bytes: Int64, time: Date)] = [:]

    override private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.downloadsDir = docs.appendingPathComponent("orVioDownloads", isDirectory: true)
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let storeDir = appSupport.appendingPathComponent("orVio", isDirectory: true)
        self.metadataURL = storeDir.appendingPathComponent("downloads.json")

        super.init()

        try? FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: storeDir, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)

        loadMetadata()
    }

    // MARK: - Public API

    func enqueue(
        item: CatalogItem,
        videoId: String,
        episodeTitle: String?,
        stream: StreamSource
    ) {
        guard let rawURL = stream.url, let url = URL(string: rawURL), stream.isDirectPlayable else { return }

        // Avoid duplicate downloads of the same videoId
        if let existingIdx = items.firstIndex(where: { $0.videoId == videoId }) {
            if items[existingIdx].state == .completed || items[existingIdx].state == .downloading {
                return
            }
            resume(id: items[existingIdx].id)
            return
        }

        let ext = safeExtension(from: stream.filename ?? url.pathExtension)
        let safeName = sanitizedFilename(base: "\(item.name)-\(episodeTitle ?? videoId)", ext: ext)
        let entryId = UUID().uuidString

        let dl = DownloadItem(
            id: entryId,
            item: item,
            videoId: videoId,
            episodeTitle: episodeTitle,
            sourceURL: rawURL,
            localFilename: safeName,
            qualityHint: stream.resolutionBadge ?? stream.codecBadge,
            state: .downloading,
            bytesWritten: 0,
            totalBytes: stream.sizeBytes ?? 0,
            bytesPerSecond: 0,
            createdAt: Date(),
            errorMessage: nil
        )
        items.insert(dl, at: 0)
        startTask(for: entryId, url: url, resumeData: nil)
        saveMetadata()
    }

    func pause(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if let task = activeTasks.removeValue(forKey: id) {
            taskIdToItemId.removeValue(forKey: task.taskIdentifier)
            task.cancel { [weak self] data in
                Task { @MainActor in
                    if let data, let self {
                        self.resumeDataStore[id] = data
                    }
                }
            }
        }
        items[idx].state = .paused
        items[idx].bytesPerSecond = 0
        speedSnapshots.removeValue(forKey: id)
        saveMetadata()
    }

    func resume(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }),
              let url = URL(string: items[idx].sourceURL) else { return }
        items[idx].state = .downloading
        items[idx].errorMessage = nil
        let resumeData = resumeDataStore.removeValue(forKey: id)
        startTask(for: id, url: url, resumeData: resumeData)
        saveMetadata()
    }

    func remove(id: String) {
        if let task = activeTasks.removeValue(forKey: id) {
            taskIdToItemId.removeValue(forKey: task.taskIdentifier)
            task.cancel()
        }
        resumeDataStore.removeValue(forKey: id)
        speedSnapshots.removeValue(forKey: id)
        if let idx = items.firstIndex(where: { $0.id == id }) {
            let fileURL = localFileURL(for: items[idx])
            try? FileManager.default.removeItem(at: fileURL)
            items.remove(at: idx)
        }
        saveMetadata()
    }

    func localFileURL(for dl: DownloadItem) -> URL {
        downloadsDir.appendingPathComponent(dl.localFilename)
    }

    func completedDownload(for videoId: String) -> DownloadItem? {
        items.first { $0.videoId == videoId && $0.state == .completed && FileManager.default.fileExists(atPath: localFileURL(for: $0).path) }
    }

    func totalDiskBytes() -> Int64 {
        items.filter { $0.state == .completed }.reduce(0) { sum, dl in
            let url = localFileURL(for: dl)
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(sz)
        }
    }

    // MARK: - Task Management

    private func startTask(for id: String, url: URL, resumeData: Data?) {
        let task: URLSessionDownloadTask
        if let resumeData {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: url)
        }
        activeTasks[id] = task
        taskIdToItemId[task.taskIdentifier] = id
        speedSnapshots[id] = (0, Date())
        task.resume()
    }

    // MARK: - URLSessionDownloadDelegate

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let taskId = downloadTask.taskIdentifier
        Task { @MainActor in
            guard let id = self.taskIdToItemId[taskId],
                  let idx = self.items.firstIndex(where: { $0.id == id }) else { return }

            let now = Date()
            if let snap = self.speedSnapshots[id] {
                let dt = now.timeIntervalSince(snap.time)
                if dt >= 0.45 {
                    let rate = Double(totalBytesWritten - snap.bytes) / max(dt, 0.1)
                    self.items[idx].bytesPerSecond = max(0, Int64(rate))
                    self.speedSnapshots[id] = (totalBytesWritten, now)
                }
            } else {
                self.speedSnapshots[id] = (totalBytesWritten, now)
            }

            self.items[idx].bytesWritten = totalBytesWritten
            if totalBytesExpectedToWrite > 0 {
                self.items[idx].totalBytes = totalBytesExpectedToWrite
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let taskId = downloadTask.taskIdentifier
        // Copy out of URLSession's ephemeral temp path synchronously before returning!
        let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent("orvio-dl-\(UUID().uuidString)")
        let copied = (try? FileManager.default.moveItem(at: location, to: tempCopy)) != nil

        Task { @MainActor in
            guard let id = self.taskIdToItemId.removeValue(forKey: taskId),
                  let idx = self.items.firstIndex(where: { $0.id == id }) else {
                try? FileManager.default.removeItem(at: tempCopy)
                return
            }
            self.activeTasks.removeValue(forKey: id)
            self.speedSnapshots.removeValue(forKey: id)

            guard copied else {
                self.items[idx].state = .failed
                self.items[idx].errorMessage = "Could not move completed download."
                self.saveMetadata()
                return
            }

            let dest = self.localFileURL(for: self.items[idx])
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: tempCopy, to: dest)
                let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? self.items[idx].bytesWritten
                self.items[idx].bytesWritten = size
                self.items[idx].totalBytes = max(self.items[idx].totalBytes, size)
                self.items[idx].bytesPerSecond = 0
                self.items[idx].state = .completed
                self.items[idx].errorMessage = nil
            } catch {
                try? FileManager.default.removeItem(at: tempCopy)
                self.items[idx].state = .failed
                self.items[idx].errorMessage = error.localizedDescription
            }
            self.saveMetadata()
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsErr = error as NSError
        // Ignore intentional cancel (handled by pause/remove)
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        let taskId = task.taskIdentifier
        Task { @MainActor in
            guard let id = self.taskIdToItemId.removeValue(forKey: taskId),
                  let idx = self.items.firstIndex(where: { $0.id == id }) else { return }
            self.activeTasks.removeValue(forKey: id)
            self.speedSnapshots.removeValue(forKey: id)
            self.items[idx].bytesPerSecond = 0
            self.items[idx].state = .failed
            self.items[idx].errorMessage = error.localizedDescription
            self.saveMetadata()
        }
    }

    // MARK: - Persistence & Helpers

    private func loadMetadata() {
        guard let data = try? Data(contentsOf: metadataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard var decoded = try? decoder.decode([DownloadItem].self, from: data) else { return }
        for i in decoded.indices {
            if decoded[i].state == .downloading {
                decoded[i].state = .paused
                decoded[i].bytesPerSecond = 0
            } else if decoded[i].state == .completed {
                if !FileManager.default.fileExists(atPath: localFileURL(for: decoded[i]).path) {
                    decoded[i].state = .failed
                    decoded[i].errorMessage = "File removed from device."
                }
            }
        }
        items = decoded
    }

    private func saveMetadata() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    private func safeExtension(from raw: String) -> String {
        let candidate = (raw as NSString).pathExtension.isEmpty ? raw : (raw as NSString).pathExtension
        let low = candidate.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let allowed = ["mp4", "m4v", "mov", "mkv", "avi", "webm", "ts"]
        return allowed.contains(low) ? low : "mp4"
    }

    private func sanitizedFilename(base: String, ext: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let clean = base.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let prefix = String(String(clean).prefix(64)).trimmingCharacters(in: .whitespacesAndNewlines)
        let stamp = Int(Date().timeIntervalSince1970)
        return "\(prefix.isEmpty ? "orVio" : prefix)-\(stamp).\(ext)"
    }
}
