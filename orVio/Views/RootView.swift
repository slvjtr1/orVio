import SwiftUI
import UIKit

struct PlaybackRequest: Identifiable, Hashable, Sendable {
    let id = UUID()
    let item: CatalogItem
    let videoId: String
    let episodeTitle: String?
    let streamURL: URL
    let startAtSec: Double
    let previousEpisode: VideoEpisode?
    let nextEpisode: VideoEpisode?
    let subtitles: [SubtitleTrack]
    let qualityHint: String?
    var codecHint: String? = nil
    var audioHint: String? = nil
    var containerHint: String? = nil
    var hdrHint: String? = nil
}

struct NextEpisodeRequest: Identifiable {
    let id = UUID()
    let item: CatalogItem
    let episode: VideoEpisode
}

struct RootView: View {
    @Environment(LocalStore.self) private var store
    @Environment(OrVioThemeManager.self) private var theme
    @Binding var pendingAddonURL: String?

    @State private var selectedTab: OrVioTab = .home
    @State private var isDockCollapsed = false
    @State private var isKeyboardVisible = false
    @State private var focusSearchTrigger = false
    @State private var activePlayback: PlaybackRequest?
    @State private var nextEpisodePrompt: NextEpisodeRequest?
    @State private var showAddonPrompt = false
    @State private var addonPromptMessage = ""

    private func handleScrollDelta(_ delta: CGFloat) {
        guard store.enableDockCollapse else { return }
        if delta < -18 && isDockCollapsed {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                isDockCollapsed = false
            }
        } else if delta > 28 && !isDockCollapsed {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                isDockCollapsed = true
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            OrVioPalette.ambientBackdrop(accent: theme.preset.accent)

            Group {
                switch selectedTab {
                case .home:
                    HomeView(
                        onPlay: { activePlayback = $0 },
                        onOpenSearch: {
                            selectedTab = .discover
                            focusSearchTrigger = true
                        },
                        onScrollDelta: handleScrollDelta
                    )
                case .discover:
                    SearchView(
                        focusSearchTrigger: $focusSearchTrigger,
                        onPlay: { activePlayback = $0 },
                        onScrollDelta: handleScrollDelta
                    )
                case .library:
                    LibraryView(
                        onPlay: { activePlayback = $0 },
                        onScrollDelta: handleScrollDelta
                    )
                case .calendar:
                    CalendarView(
                        onPlay: { activePlayback = $0 },
                        onScrollDelta: handleScrollDelta
                    )
                case .settings:
                    SettingsView(onScrollDelta: handleScrollDelta)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            OrVioLiquidDock(
                selectedTab: $selectedTab,
                isCollapsed: $isDockCollapsed,
                isKeyboardVisible: isKeyboardVisible,
                collapseEnabled: store.enableDockCollapse,
                theme: theme
            )
            .padding(.bottom, 6)
        }
        .environment(
            \.layoutDirection,
            store.appLanguage == .arabic ? .rightToLeft : .leftToRight
        )
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { isKeyboardVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { isKeyboardVisible = false }
        }
        .fullScreenCover(item: $activePlayback) { req in
            PlayerView(
                request: req,
                onClose: { activePlayback = nil },
                onRequestEpisode: { item, targetEp in
                    activePlayback = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        nextEpisodePrompt = NextEpisodeRequest(item: item, episode: targetEp)
                    }
                }
            )
            .environment(store)
            .environment(theme)
        }
        .sheet(item: $nextEpisodePrompt) { nextReq in
            SourcesSheet(
                item: nextReq.item,
                videoId: nextReq.episode.id,
                episodeTitle: nextReq.episode.displayTitle,
                previousEpisode: nil,
                nextEpisode: nil,
                resumeSec: 0,
                onPlay: { req in
                    nextEpisodePrompt = nil
                    activePlayback = req
                }
            )
            .environment(store)
            .environment(theme)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: pendingAddonURL) { _, newURL in
            guard let raw = newURL else { return }
            pendingAddonURL = nil
            Task {
                do {
                    let addon = try await AddonClient.shared.fetchManifest(from: raw)
                    store.upsertAddon(addon)
                    addonPromptMessage = "Installed \"\(addon.manifest.name)\" locally."
                } catch {
                    addonPromptMessage = error.localizedDescription
                }
                showAddonPrompt = true
            }
        }
        .alert("Add-on", isPresented: $showAddonPrompt) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(addonPromptMessage)
        }
    }
}
