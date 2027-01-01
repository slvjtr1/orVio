import SwiftUI
import UIKit

// MARK: - Explicit Gesture State Machine

enum DockGestureState: Equatable, Sendable {
    case idle
    case pressing(tab: OrVioTab)
    case dragging(origin: OrVioTab, currentX: CGFloat, preview: OrVioTab)

    var isDragging: Bool {
        if case .dragging = self { return true }
        return false
    }

    var isEngaged: Bool {
        switch self {
        case .idle: return false
        case .pressing, .dragging: return true
        }
    }

    var previewTab: OrVioTab? {
        switch self {
        case .idle: return nil
        case .pressing(let tab): return tab
        case .dragging(_, _, let preview): return preview
        }
    }

    var originTab: OrVioTab? {
        if case .dragging(let origin, _, _) = self { return origin }
        return nil
    }
}

// MARK: - Measured Geometry & Smooth Morph Interpolation (RTL-safe)

struct DockGeometry: Equatable {
    var tabFrames: [OrVioTab: CGRect] = [:]
    var dockSize: CGSize = .zero

    /// Frames sorted left-to-right in visual coordinates (automatically respects Arabic RTL).
    var orderedEntries: [(tab: OrVioTab, frame: CGRect)] {
        tabFrames
            .map { (tab: $0.key, frame: $0.value) }
            .sorted { $0.frame.midX < $1.frame.midX }
    }

    /// Clamps drag center strictly within the leftmost and rightmost measured tab centers
    /// so the active glass lens never escapes the stationary dock shell.
    func clampedCenterX(_ x: CGFloat) -> CGFloat {
        let sorted = orderedEntries
        guard let first = sorted.first, let last = sorted.last else {
            return min(max(x, 0), max(dockSize.width, 0))
        }
        return min(max(x, first.frame.midX), last.frame.midX)
    }

    /// Resolves the nearest tab horizontally to `x` using actual measured frames.
    func nearestTab(to x: CGFloat, fallback: OrVioTab) -> OrVioTab {
        var best = fallback
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (tab, frame) in tabFrames {
            let dist = abs(frame.midX - x)
            if dist < bestDist {
                bestDist = dist
                best = tab
            }
        }
        return best
    }

    /// Continuously interpolates lens size & position between neighboring tabs during drag
    /// so the glass capsule smoothly expands/contracts while gliding between destinations.
    func lensMetrics(for activeTab: OrVioTab, gestureState: DockGestureState) -> (centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat)? {
        guard let fallbackFrame = tabFrames[activeTab] else { return nil }

        guard case .dragging(_, let rawX, _) = gestureState else {
            return (fallbackFrame.midX, fallbackFrame.midY, fallbackFrame.width, fallbackFrame.height)
        }

        let x = clampedCenterX(rawX)
        let sorted = orderedEntries
        guard sorted.count >= 2 else {
            return (x, fallbackFrame.midY, fallbackFrame.width, fallbackFrame.height)
        }

        for idx in 0..<(sorted.count - 1) {
            let left = sorted[idx].frame
            let right = sorted[idx + 1].frame
            if x >= left.midX && x <= right.midX {
                let span = max(right.midX - left.midX, 1)
                let t = (x - left.midX) / span
                let interpW = left.width + (right.width - left.width) * t
                let interpH = left.height + (right.height - left.height) * t
                let interpY = left.midY + (right.midY - left.midY) * t
                return (x, interpY, interpW, interpH)
            }
        }

        return (x, fallbackFrame.midY, fallbackFrame.width, fallbackFrame.height)
    }

    /// Subtle horizontal lens elongation when gliding rapidly between positions (0.0...0.06).
    func dragStretchFactor(gestureState: DockGestureState) -> CGFloat {
        guard case .dragging(_, let rawX, let preview) = gestureState,
              let previewFrame = tabFrames[preview] else { return 1.0 }
        let dist = abs(clampedCenterX(rawX) - previewFrame.midX)
        let normalized = min(dist / max(previewFrame.width * 0.5, 1), 1.0)
        return 1.0 + (0.055 * normalized)
    }
}

// MARK: - Preference Keys

struct DockTabFrameKey: PreferenceKey {
    static let defaultValue: [OrVioTab: CGRect] = [:]
    static func reduce(value: inout [OrVioTab: CGRect], nextValue: () -> [OrVioTab: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// MARK: - Dedicated Haptics Controller

@MainActor
final class DockHaptics {
    private let impact = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()

    func prepare() {
        impact.prepare()
        selection.prepare()
    }

    func tapSwitch() {
        selection.selectionChanged()
        selection.prepare()
    }

    func beginDrag() {
        impact.impactOccurred(intensity: 0.65)
        selection.prepare()
    }

    func crossDestination() {
        selection.selectionChanged()
        selection.prepare()
    }

    func commitDrag() {
        impact.impactOccurred(intensity: 0.48)
    }

    func expandCollapse() {
        impact.impactOccurred(intensity: 0.52)
    }
}
