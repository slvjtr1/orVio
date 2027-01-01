import Foundation
import Observation

/// Pure on-device "Play Best" stream scorer & learned playback compatibility engine.
/// Inspired by device-capability scoring: ranks streams against user preferences,
/// language, resolution cap, HDR preference, and past playback refusals without any server.
@MainActor
@Observable
final class SmartStreamPicker {
    static let shared = SmartStreamPicker()

    private let refusedKey = "orvio.refusedFormats"
    /// Format bitmask counts: >= 2 failures temporarily deprioritize a format until it plays again.
    private var refusalCounts: [String: Int] = [:]
    /// Session-only list of URLs that failed to open so "Play Best" automatically tries the next stream.
    private var failedURLs: Set<String> = []

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: refusedKey) as? [String: Int] {
            self.refusalCounts = saved
        }
    }

    func markURLFailed(_ url: URL) {
        failedURLs.insert(url.absoluteString.lowercased())
    }

    func isURLFailed(_ urlString: String?) -> Bool {
        guard let urlString else { return false }
        return failedURLs.contains(urlString.lowercased())
    }

    func clearSessionFailures() {
        failedURLs.removeAll()
    }

    func formatTags(for stream: StreamSource) -> [String] {
        var tags: [String] = []
        if let c = stream.codecBadge { tags.append(c) }
        if let h = stream.hdrBadge { tags.append(h) }
        if let r = stream.resolutionBadge { tags.append(r) }
        if let a = stream.audioCodecBadge { tags.append(a) }
        return tags
    }

    func recordFormatFailure(codec: String?, hdr: String?) {
        var changed = false
        if let c = codec, !c.isEmpty, (c == "AV1" || c == "HEVC") {
            refusalCounts[c, default: 0] += 1
            changed = true
        }
        if let h = hdr, h == "DV" {
            refusalCounts["DV", default: 0] += 1
            changed = true
        }
        if changed { persist() }
    }

    func recordFormatSuccess(codec: String?, hdr: String?) {
        var changed = false
        if let c = codec, refusalCounts[c] != nil {
            refusalCounts.removeValue(forKey: c)
            changed = true
        }
        if let h = hdr, refusalCounts[h] != nil {
            refusalCounts.removeValue(forKey: h)
            changed = true
        }
        if changed { persist() }
    }

    func resetLearnedRefusals() {
        refusalCounts.removeAll()
        failedURLs.removeAll()
        UserDefaults.standard.removeObject(forKey: refusedKey)
    }

    func learnedRefusalsSummary() -> String {
        let avoided = refusalCounts.filter { $0.value >= 2 }.map(\.key).sorted()
        return avoided.isEmpty ? "None" : avoided.joined(separator: ", ")
    }

    struct ScoredStream: Identifiable {
        var id: String { stream.id }
        let stream: StreamSource
        let score: Double
        let reason: String
    }

    func rank(
        streams: [StreamSource],
        preferredAudioLang: String,
        qualityCap: PreferredQualityCap,
        hdrPref: HDRPreference
    ) -> [ScoredStream] {
        let langTokens = languageTokens(for: preferredAudioLang)

        return streams.map { s in
            var score: Double = 0
            var reasons: [String] = []

            // 1. Direct playability is critical on iOS
            if s.isDirectPlayable {
                score += 1000
            } else {
                score -= 900
            }

            // 2. Skip links that already failed this session
            if isURLFailed(s.url) {
                score -= 1200
                reasons.append("Previously failed")
            }

            // 3. Reject obvious CAM / TS / low-quality junk
            let hay = (s.name + " " + s.title + " " + (s.filename ?? "")).lowercased()
            if hay.contains(" cam ") || hay.contains("hdcam") || hay.contains("tsrip") || hay.contains("telesync") || hay.contains("workprint") {
                score -= 600
                reasons.append("Low-quality CAM")
            }

            // 4. Resolution vs user quality cap
            let rank = s.resolutionRank
            let capRank = qualityCap.maxRank
            if capRank > 0 && rank > capRank {
                score -= 350
            } else {
                score += Double(rank * 95)
                if let res = s.resolutionBadge { reasons.append(res) }
            }

            // 5. HDR / Dolby Vision preference + learned refusal check
            if let hdr = s.hdrBadge {
                if hdrPref == .sdrOnly {
                    score -= 220
                } else if (refusalCounts[hdr] ?? 0) >= 2 {
                    score -= 260
                } else {
                    score += (hdr == "DV" ? 45 : 35)
                    reasons.append(hdr)
                }
            }

            // 6. Video codec preference + learned refusal check
            if let codec = s.codecBadge {
                if (refusalCounts[codec] ?? 0) >= 2 {
                    score -= 260
                } else if codec == "HEVC" {
                    score += 40
                    reasons.append("HEVC")
                } else if codec == "H.264" {
                    score += 32
                } else if codec == "AV1" {
                    score += 24
                }
            }

            // 7. Audio codec quality
            if let audio = s.audioCodecBadge {
                switch audio {
                case "TrueHD", "DTS-HD": score += 28
                case "EAC3", "DTS":      score += 25
                case "AC3", "FLAC":      score += 20
                case "Opus", "AAC":      score += 15
                default: break
                }
            }

            // 8. Language match
            let langHit = langTokens.contains { hay.contains($0) }
            if langHit {
                score += 120
                reasons.append(preferredAudioLang.uppercased())
            } else if hay.contains("multi") || hay.contains("dual") {
                score += 60
                reasons.append("MULTI")
            }

            // 9. Container preference (MP4/HLS play natively on AVPlayer with lowest power)
            if s.containerBadge == "MP4" || s.containerBadge == "HLS" {
                score += 22
            } else if s.containerBadge == "MKV" {
                score += 16
            }

            // 10. Sensible size preference (avoid tiny starved rips or absurdly huge 90GB files on mobile)
            if let bytes = s.sizeBytes, bytes > 0 {
                let gb = Double(bytes) / 1_073_741_824.0
                if gb >= 0.6 && gb <= 18.0 {
                    score += min(gb * 2.0, 28.0)
                } else if gb > 40.0 {
                    score -= 35
                }
            }

            return ScoredStream(stream: s, score: score, reason: reasons.prefix(3).joined(separator: " · "))
        }
        .sorted { $0.score > $1.score }
    }

    func pickBest(
        streams: [StreamSource],
        preferredAudioLang: String,
        qualityCap: PreferredQualityCap,
        hdrPref: HDRPreference
    ) -> ScoredStream? {
        rank(
            streams: streams,
            preferredAudioLang: preferredAudioLang,
            qualityCap: qualityCap,
            hdrPref: hdrPref
        )
        .first { $0.stream.isDirectPlayable && !isURLFailed($0.stream.url) }
    }

    private func languageTokens(for code: String) -> [String] {
        switch code.lowercased() {
        case "ara": return ["arabic", "🇸🇦", " ara ", ".ara.", "[ar]"]
        case "eng": return ["english", "🇬🇧", "🇺🇸", " eng ", ".eng.", "[en]"]
        case "jpn": return ["japanese", "🇯🇵", " jpn ", ".jpn.", "[ja]"]
        case "fre": return ["french", "🇫🇷", " fre ", ".fre.", "vf", "vff"]
        case "spa": return ["spanish", "🇪🇸", " spa ", ".spa.", "latino"]
        default:    return [code.lowercased()]
        }
    }

    private func persist() {
        UserDefaults.standard.set(refusalCounts, forKey: refusedKey)
    }
}
