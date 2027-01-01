import SwiftUI

@main
struct orVioApp: App {
    @UIApplicationDelegateAdaptor(OrVioAppDelegate.self) private var appDelegate
    @State private var store = LocalStore()
    @State private var theme = OrVioThemeManager()
    @State private var pendingAddonURL: String?

    init() {
        // Modest URLCache for metadata/JSON (images use downsampled OrVioImageCache)
        URLCache.shared = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 64 * 1024 * 1024
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView(pendingAddonURL: $pendingAddonURL)
                .environment(store)
                .environment(theme)
                .preferredColorScheme(.dark)
                .tint(theme.preset.highlight)
                .onOpenURL { url in
                    let raw = url.absoluteString
                    if raw.lowercased().hasPrefix("stremio://") || raw.lowercased().hasPrefix("orvio://") {
                        pendingAddonURL = raw
                    }
                }
        }
    }
}
