import SwiftUI
import UIKit

/// Application delegate enabling runtime orientation control for full-screen video playback.
final class OrVioAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppOrientationManager.shared.allowedMask
    }
}

/// Manages real iOS interface orientation changes using UIWindowScene.requestGeometryUpdate
/// coordinated with OrVioAppDelegate.supportedInterfaceOrientationsFor.
@MainActor
final class AppOrientationManager {
    static let shared = AppOrientationManager()

    private(set) var allowedMask: UIInterfaceOrientationMask = .allButUpsideDown

    private init() {}

    /// Returns true if the active window scene is currently in a landscape orientation.
    var isCurrentlyLandscape: Bool {
        guard let scene = activeWindowScene else { return false }
        return scene.effectiveGeometry.interfaceOrientation.isLandscape
    }

    /// Toggles between Landscape (fullscreen cinema) and Portrait playback orientations.
    /// Returns the requested target orientation state (`true` = landscape).
    @discardableResult
    func togglePlayerOrientation() -> Bool {
        let targetLandscape = !isCurrentlyLandscape
        if targetLandscape {
            lock(to: .landscape, request: .landscapeRight)
        } else {
            lock(to: .portrait, request: .portrait)
        }
        return targetLandscape
    }

    /// Explicitly locks to landscape fullscreen playback.
    func enterLandscape() {
        lock(to: .landscape, request: .landscapeRight)
    }

    /// Explicitly switches back to portrait playback.
    func exitToPortrait() {
        lock(to: .portrait, request: .portrait)
    }

    /// Restores normal app-wide auto-rotation and gently returns to portrait if the player was landscape-locked.
    func restoreAfterPlayerDismiss(returnToPortrait: Bool = true) {
        if returnToPortrait && isCurrentlyLandscape {
            allowedMask = .allButUpsideDown
            notifyOrientationSupportChanged()
            activeWindowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
        } else {
            allowedMask = .allButUpsideDown
            notifyOrientationSupportChanged()
        }
    }

    private func lock(to mask: UIInterfaceOrientationMask, request: UIInterfaceOrientationMask) {
        allowedMask = mask
        notifyOrientationSupportChanged()
        guard let scene = activeWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: request)) { _ in
            // iPad multitasking or system orientation locks may decline programmatic rotation gracefully.
        }
    }

    private func notifyOrientationSupportChanged() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                window.rootViewController?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    private var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
}
