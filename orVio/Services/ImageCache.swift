import SwiftUI
import UIKit
import ImageIO
import CryptoKit

/// Lightweight, hardware-friendly image cache with background downsampling.
/// Decodes posters at the exact target pixel size off the main thread so RAM stays
/// minimal and scrolling stays silky smooth at 60/120 Hz even on iPhone 11 / 12 / 13.
final class OrVioImageCache: @unchecked Sendable {
    static let shared = OrVioImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let diskDir: URL
    private let decodeQueue = DispatchQueue(label: "app.orvio.imagedecode", qos: .userInitiated, attributes: .concurrent)

    private init() {
        memory.countLimit = 180
        memory.totalCostLimit = 48 * 1024 * 1024 // 48 MB cap for older iPhones
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        diskDir = caches.appendingPathComponent("orVioImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    func loadImage(urlString: String, maxPixelSize: CGFloat) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        let bucket = Int(max(120, (maxPixelSize / 120).rounded(.up) * 120))
        let key = "\(urlString)#\(bucket)" as NSString

        if let hit = memory.object(forKey: key) {
            return hit
        }

        let fileURL = diskURL(for: key as String)
        if let diskImage = await readAndDecode(from: fileURL, maxPixel: CGFloat(bucket)) {
            let cost = Int(diskImage.size.width * diskImage.size.height * 4)
            memory.setObject(diskImage, forKey: key, cost: cost)
            return diskImage
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  !data.isEmpty else { return nil }
            decodeQueue.async {
                try? data.write(to: fileURL, options: .atomic)
            }
            guard let img = await downsample(data: data, maxPixel: CGFloat(bucket)) else { return nil }
            let cost = Int(img.size.width * img.size.height * 4)
            memory.setObject(img, forKey: key, cost: cost)
            return img
        } catch {
            return nil
        }
    }

    func updateMemoryLimit(mb: Int) {
        let clamped = max(16, min(mb, 160))
        memory.totalCostLimit = clamped * 1024 * 1024
    }

    func clearAll() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDir)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
    }

    func diskSizeBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskDir,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        return files.reduce(0) { sum, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(size)
        }
    }

    private func diskURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return diskDir.appendingPathComponent(name)
    }

    private func readAndDecode(from url: URL, maxPixel: CGFloat) async -> UIImage? {
        await withCheckedContinuation { cont in
            decodeQueue.async {
                guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: Self.downsampleSync(data: data, maxPixel: maxPixel))
            }
        }
    }

    private func downsample(data: Data, maxPixel: CGFloat) async -> UIImage? {
        await withCheckedContinuation { cont in
            decodeQueue.async {
                cont.resume(returning: Self.downsampleSync(data: data, maxPixel: maxPixel))
            }
        }
    }

    private static func downsampleSync(data: Data, maxPixel: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let thumbOpts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct OrVioRemoteImage<Placeholder: View>: View {
    let urlString: String?
    var maxPixelSize: CGFloat = 480
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: urlString) {
            guard let urlString, !urlString.isEmpty else {
                image = nil
                return
            }
            if let loaded = await OrVioImageCache.shared.loadImage(
                urlString: urlString,
                maxPixelSize: maxPixelSize
            ) {
                if !Task.isCancelled {
                    image = loaded
                }
            }
        }
    }
}
