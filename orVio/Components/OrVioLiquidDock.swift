import SwiftUI
import UIKit

/// orVio Beta 1.2.0 — Native Apple Liquid Glass Navigation Dock
///
/// Architecture highlights:
/// - **Zero nested `glassEffect()` calls**: The stationary outer dock shell and the single
///   persistent morphing selection lens are rendered as **peers** inside the same
///   `GlassEffectContainer`, so iOS 26 Liquid Glass refraction, lensing, and background
///   adaptation remain completely clear and alive.
/// - **Single continuous selection lens**: Never tears down or duplicates capsules between
///   tap and drag; smoothly interpolates both `midX` and `width` across measured RTL-safe
///   frames with an explicit `DockGestureState` machine.
/// - **Stationary shell, interactive lens**: Only the active lens carries `Glass.interactive()`,
///   keeping the outer dock firmly anchored during horizontal gliding.
struct OrVioLiquidGlassDock: View {
    @Binding var selectedTab: OrVioTab
    @Binding var isCollapsed: Bool
    var isKeyboardVisible: Bool
    var collapseEnabled: Bool
    var theme: OrVioThemeManager

    @Namespace private var glassNS
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LocalStore.self) private var store

    @State private var geometry = DockGeometry()
    @State private var gestureState: DockGestureState = .idle
    @State private var haptics = DockHaptics()

    private let dockSpace = "orvio.dock.space"

    private var reduceMotion: Bool { systemReduceMotion || store.reduceAnimations }
    private var effectiveCollapsed: Bool { collapseEnabled && isCollapsed }

    /// The destination highlighted visually (live preview while dragging, otherwise committed tab).
    private var visualActiveTab: OrVioTab {
        if case .dragging(_, _, let preview) = gestureState {
            return preview
        }
        return selectedTab
    }

    var body: some View {
        Group {
            if !isKeyboardVisible {
                HStack(spacing: 0) {
                    if effectiveCollapsed {
                        collapsedPill
                        Spacer(minLength: 0)
                    } else {
                        expandedDock
                    }
                }
                .padding(.horizontal, 14)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .move(edge: .bottom).combined(with: .opacity)
                )
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && gestureState != .idle {
                cancelGestureSmoothly()
            }
        }
        .onChange(of: isKeyboardVisible) { _, visible in
            if visible && gestureState != .idle {
                cancelGestureSmoothly()
            }
        }
    }

    // MARK: - Expanded Continuous Glass Dock

    private var expandedDock: some View {
        GlassEffectContainer(spacing: 0) {
            ZStack {
                // PEER 1: Exact frame-0 layout driver carrying the stationary glass shell behind peers.
                // Placed strictly OUTSIDE `.opacity(0)` so the shell renders at full opacity while
                // keeping `shell` and `activeLens` as siblings inside `GlassEffectContainer`.
                tabRowLayout
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .background {
                        OrVioDockShellSurface(
                            theme: theme,
                            glassNS: glassNS,
                            reduceMotion: reduceMotion
                        )
                        .allowsHitTesting(false)
                    }

                // PEER 2: Single persistent morphing Liquid Glass selection lens.
                if let metrics = geometry.lensMetrics(for: visualActiveTab, gestureState: gestureState),
                   geometry.dockSize.width > 1,
                   geometry.dockSize.height > 1 {
                    OrVioActiveGlassLens(
                        metrics: metrics,
                        dockSize: geometry.dockSize,
                        stretchX: reduceMotion ? 1.0 : geometry.dragStretchFactor(gestureState: gestureState),
                        isEngaged: gestureState.isEngaged,
                        isDragging: gestureState.isDragging,
                        theme: theme,
                        glassNS: glassNS,
                        reduceMotion: reduceMotion
                    )
                    .allowsHitTesting(false)
                }

                // PEER 3: Crisp non-glass interactive destination items rendered above both glass peers.
                HStack(spacing: 2) {
                    ForEach(OrVioTab.allCases) { tab in
                        let isSelected = (visualActiveTab == tab)
                        let isPressed = (gestureState == .pressing(tab: tab))

                        Button {
                            guard !gestureState.isDragging else { return }
                            commitSelection(tab, viaDrag: false)
                        } label: {
                            OrVioDockItemView(
                                tab: tab,
                                isSelected: isSelected,
                                isPressed: isPressed,
                                reduceMotion: reduceMotion,
                                theme: theme
                            )
                        }
                        .buttonStyle(.plain)
                        .background {
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: DockTabFrameKey.self,
                                    value: [tab: geo.frame(in: .named(dockSpace))]
                                )
                            }
                        }
                        .accessibilityLabel(tab.title)
                        .accessibilityHint(tab.accessibilityHint)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 5)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { geometry.dockSize = proxy.size }
                            .onChange(of: proxy.size) { _, newSize in geometry.dockSize = newSize }
                    }
                }
            }
            .coordinateSpace(name: dockSpace)
            .fixedSize(horizontal: false, vertical: true)
            .onPreferenceChange(DockTabFrameKey.self) { geometry.tabFrames = $0 }
            .simultaneousGesture(longPressDragGesture)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("orVio Navigation")
        .accessibilityAdjustableAction { direction in
            let all = OrVioTab.allCases
            guard let idx = all.firstIndex(of: selectedTab) else { return }
            let nextIdx = direction == .increment
                ? min(idx + 1, all.count - 1)
                : max(idx - 1, 0)
            commitSelection(all[nextIdx], viaDrag: false)
        }
    }

    private var tabRowLayout: some View {
        HStack(spacing: 2) {
            ForEach(OrVioTab.allCases) { tab in
                OrVioDockItemView(
                    tab: tab,
                    isSelected: false,
                    isPressed: false,
                    reduceMotion: true,
                    theme: theme
                )
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
    }

    // MARK: - Collapsed Compact Pill (Morphs via shared glassEffectID)

    private var collapsedPill: some View {
        GlassEffectContainer(spacing: 0) {
            Button {
                haptics.expandCollapse()
                withAnimation(settleAnimation) {
                    isCollapsed = false
                    selectedTab = .home
                }
            } label: {
                Image(systemName: selectedTab == .home ? "house.fill" : selectedTab.selectedIcon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(OrVioPalette.primaryText)
                    .frame(width: 52, height: 52)
                    .background {
                        collapsedGlassSurface
                            .allowsHitTesting(false)
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 8)
            .accessibilityLabel("Expand navigation and return Home")
        }
    }

    @ViewBuilder
    private var collapsedGlassSurface: some View {
        if #available(iOS 26.0, *) {
            Circle()
                .fill(.clear)
                .glassEffect(.regular.tint(theme.preset.activeGlassTint).interactive(), in: .circle)
                .glassEffectID("orvio.dock.shell", in: glassNS)
                .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                .overlay {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.26), Color.white.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.6
                        )
                }
        } else {
            // Compatibility path only when native iOS 26 Liquid Glass is unavailable.
            Circle()
                .fill(theme.preset.deep.opacity(0.75))
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.75))
        }
    }

    // MARK: - Gesture State Machine (Tap vs Long-Press vs Continuous Drag vs Cancel)

    private var longPressDragGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.22, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(dockSpace)))
            .onChanged { value in
                switch value {
                case .first(true):
                    haptics.prepare()
                    if gestureState == .idle {
                        withAnimation(pressAnimation) {
                            gestureState = .pressing(tab: selectedTab)
                        }
                    }

                case .second(true, let drag?):
                    let clampedX = geometry.clampedCenterX(drag.location.x)
                    let targetTab = geometry.nearestTab(to: clampedX, fallback: selectedTab)

                    switch gestureState {
                    case .idle, .pressing:
                        haptics.beginDrag()
                        withAnimation(dragFollowAnimation) {
                            gestureState = .dragging(
                                origin: selectedTab,
                                currentX: clampedX,
                                preview: targetTab
                            )
                        }
                    case .dragging(let origin, _, let previousPreview):
                        if targetTab != previousPreview {
                            haptics.crossDestination()
                        }
                        withAnimation(dragFollowAnimation) {
                            gestureState = .dragging(
                                origin: origin,
                                currentX: clampedX,
                                preview: targetTab
                            )
                        }
                    }

                default:
                    break
                }
            }
            .onEnded { value in
                if case .second(true, let drag?) = value {
                    let clampedX = geometry.clampedCenterX(drag.location.x)
                    let targetTab = geometry.nearestTab(to: clampedX, fallback: selectedTab)
                    commitSelection(targetTab, viaDrag: true)
                } else {
                    cancelGestureSmoothly()
                }
            }
    }

    private func commitSelection(_ tab: OrVioTab, viaDrag: Bool) {
        let changed = (tab != selectedTab)
        if viaDrag {
            haptics.commitDrag()
        } else if changed {
            haptics.tapSwitch()
        }
        withAnimation(settleAnimation) {
            selectedTab = tab
            isCollapsed = false
            gestureState = .idle
        }
    }

    private func cancelGestureSmoothly() {
        let restore = gestureState.originTab ?? selectedTab
        withAnimation(settleAnimation) {
            selectedTab = restore
            gestureState = .idle
        }
    }

    // MARK: - Consistent Cohesive Motion Curves

    private var pressAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.86)
    }

    private var dragFollowAnimation: Animation? {
        reduceMotion ? nil : .interactiveSpring(response: 0.14, dampingFraction: 0.90)
    }

    private var settleAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84)
    }
}

// MARK: - Stationary Outer Dock Glass Shell

private struct OrVioDockShellSurface: View {
    let theme: OrVioThemeManager
    let glassNS: Namespace.ID
    let reduceMotion: Bool

    var body: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular.tint(theme.preset.glassTint), in: .capsule)
                .glassEffectID("orvio.dock.shell", in: glassNS)
                .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                .overlay {
                    // Whisper-thin specular edge sheen for crisp dark-mode rim legibility
                    Capsule()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.22),
                                    Color.white.opacity(0.03),
                                    Color.white.opacity(0.08)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.6
                        )
                }
                .shadow(color: .black.opacity(0.42), radius: 20, x: 0, y: 10)
        } else {
            Capsule()
                .fill(theme.preset.deep.opacity(0.72))
                .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.42), radius: 20, x: 0, y: 10)
        }
    }
}

// MARK: - Single Persistent Interactive Morphing Selection Lens

private struct OrVioActiveGlassLens: View {
    let metrics: (centerX: CGFloat, centerY: CGFloat, width: CGFloat, height: CGFloat)
    let dockSize: CGSize
    let stretchX: CGFloat
    let isEngaged: Bool
    let isDragging: Bool
    let theme: OrVioThemeManager
    let glassNS: Namespace.ID
    let reduceMotion: Bool

    private var tint: Color {
        isDragging ? theme.preset.accent.opacity(0.32) : theme.preset.activeGlassTint
    }

    private var scaleY: CGFloat {
        guard !reduceMotion else { return 1.0 }
        return isDragging ? 1.08 : (isEngaged ? 1.04 : 1.0)
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                Capsule()
                    .fill(.clear)
                    .glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                    .glassEffectID("orvio.dock.active", in: glassNS)
                    .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                    .overlay {
                        Capsule()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        theme.preset.highlight.opacity(isDragging ? 0.55 : 0.34),
                                        Color.white.opacity(0.04)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.7
                            )
                    }
            } else {
                Capsule()
                    .fill(theme.preset.accent.opacity(isDragging ? 0.42 : 0.30))
                    .overlay(Capsule().stroke(theme.preset.highlight.opacity(0.35), lineWidth: 0.7))
            }
        }
        .frame(width: max(metrics.width, 1), height: max(metrics.height, 1))
        .scaleEffect(x: stretchX, y: scaleY)
        // Use offset (NOT position) so the lens never expands the ZStack layout bounds!
        .offset(
            x: metrics.centerX - dockSize.width / 2,
            y: metrics.centerY - dockSize.height / 2
        )
    }
}

// MARK: - Individual Destination Item

private struct OrVioDockItemView: View {
    let tab: OrVioTab
    let isSelected: Bool
    let isPressed: Bool
    let reduceMotion: Bool
    let theme: OrVioThemeManager

    var body: some View {
        VStack(spacing: 3) {
            Group {
                if reduceMotion {
                    Image(systemName: tab.icon(isSelected: isSelected))
                } else {
                    Image(systemName: tab.icon(isSelected: isSelected))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(isSelected ? theme.preset.highlight : OrVioPalette.secondaryText.opacity(0.92))

            Text(tab.title)
                .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? OrVioPalette.primaryText : OrVioPalette.secondaryText.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .scaleEffect(!reduceMotion && isPressed ? 0.94 : 1.0)
        .contentShape(Capsule())
    }
}

// MARK: - Backward-compatible entry alias matching RootView

typealias OrVioLiquidDock = OrVioLiquidGlassDock

// MARK: - Scroll Observer for Optional Compact Collapse

struct DockScrollModifier: ViewModifier {
    var onScrollDelta: (CGFloat) -> Void
    @State private var lastOffset: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, newY in
                let delta = newY - lastOffset
                if newY < 24 {
                    onScrollDelta(-100)
                } else if abs(delta) > 14 {
                    onScrollDelta(delta)
                }
                lastOffset = newY
            }
        } else {
            content
        }
    }
}

extension View {
    func dockScrollObserver(_ onScrollDelta: @escaping (CGFloat) -> Void) -> some View {
        modifier(DockScrollModifier(onScrollDelta: onScrollDelta))
    }
}
