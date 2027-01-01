import Foundation

/// Parses external SRT / WebVTT subtitles into timed cues with full Arabic RTL support.
struct SubtitleCue: Identifiable, Sendable {
    let id = UUID()
    let startSec: Double
    let endSec: Double
    let text: String
    let isRTL: Bool
}

enum SubtitleParser {
    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        cues.reserveCapacity(min(blocks.count, 2000))

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard !lines.isEmpty else { continue }
            guard let timeIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timeLine = lines[timeIdx]
            let parts = timeLine.components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]),
                  end > start else { continue }
            let textLines = lines[(timeIdx + 1)...]
            let rawText = textLines.joined(separator: "\n")
            let clean = stripTags(rawText)
            guard !clean.isEmpty else { continue }
            cues.append(SubtitleCue(
                startSec: start,
                endSec: end,
                text: clean,
                isRTL: containsArabicOrHebrew(clean)
            ))
        }
        return cues.sorted { $0.startSec < $1.startSec }
    }

    static func containsArabicOrHebrew(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x0600...0x06FF).contains(v) ||
               (0x0750...0x077F).contains(v) ||
               (0x08A0...0x08FF).contains(v) ||
               (0xFB50...0xFDFF).contains(v) ||
               (0xFE70...0xFEFF).contains(v) ||
               (0x0590...0x05FF).contains(v) {
                return true
            }
        }
        return false
    }

    private static func stripTags(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
         .replacingOccurrences(of: "\\{\\\\[^}]+\\}", with: "", options: .regularExpression)
         .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespaces)
            .split(separator: " ").first.map(String.init) ?? ""
        let fixed = token.replacingOccurrences(of: ",", with: ".")
        let parts = fixed.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        } else if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return nil
    }
}
