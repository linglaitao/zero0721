import UIKit

/// Locks the interface to landscape while a native engine game is on screen.
/// The app delegate exposes `mask` to UIKit, so SDL's own engine window follows
/// the same orientation rule as the SwiftUI host.
@MainActor
enum PlayOrientation {
    private(set) static var landscape = false

    static var mask: UIInterfaceOrientationMask {
        if landscape { return .landscape }
        return UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    static func lockLandscape() {
        guard !landscape else { return }
        landscape = true
        apply(.landscapeRight)
    }

    static func restorePortrait() {
        guard landscape else { return }
        landscape = false
        apply(.portrait)
    }

    private static func apply(_ target: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var controller: UIViewController? = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { error in
                NSLog("PlayOrientation: geometry update failed: %@", error.localizedDescription)
            }
        }
    }
}
