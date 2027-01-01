import Foundation
import AVFoundation
import UIKit

/// Lightweight on-device seek-preview frame generator using `AVAssetImageGenerator`.
/// Caches small thumbnails (max 160x90) bucketed to 5-second slots and silently no-ops
/// when a stream format does not support frame extraction — zero playback overhead.
@MainActor
final class SeekPreviewGenerator {
    private let cache = NSCache<NSNumber, UIImage>()
    private var generator: AVAssetImageGenerator?
    private var activeURL: URL?
    private var inFlightBuckets: Set<Int> = []

    init() {
        cache.countLimit = 40
    }

    func prepare(for url: URL, enabled: Bool) {
        guard enabled else {
            reset()
            return
        }
        let ext = url.pathExtension.lowercased()
        // Only attempt direct AVAsset frame extraction on native containers or local files
        let supported = url.isFileURL || ["mp4", "m4v", "mov", "m3u8"].contains(ext)
        guard supported else {
            reset()
            return
        }
        guard activeURL != url else { return }
        reset()
        activeURL = url

        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 160, height: 90)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        self.generator = gen
    }

    func cachedFrame(at seconds: Double) -> UIImage? {
        let bucket = max(0, Int((seconds / 5.0).rounded()))
        return cache.object(forKey: NSNumber(value: bucket))
    }

    func requestFrame(at seconds: Double, onLoaded: @escaping (UIImage) -> Void) {
        guard let generator else { return }
        let bucket = max(0, Int((seconds / 5.0).rounded()))
        if let hit = cache.object(forKey: NSNumber(value: bucket)) {
            onLoaded(hit)
            return
        }
        guard !inFlightBuckets.contains(bucket) else { return }
        inFlightBuckets.insert(bucket)

        let cmTime = CMTime(seconds: Double(bucket) * 5.0, preferredTimescale: 600)
        generator.generateCGImageAsynchronously(for: cmTime) { [weak self] cgImage, _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.inFlightBuckets.remove(bucket)
                guard let cgImage else { return }
                let img = UIImage(cgImage: cgImage)
                self.cache.setObject(img, forKey: NSNumber(value: bucket))
                onLoaded(img)
            }
        }
    }

    func reset() {
        generator?.cancelAllCGImageGeneration()
        generator = nil
        activeURL = nil
        inFlightBuckets.removeAll()
        cache.removeAllObjects()
    }
}
