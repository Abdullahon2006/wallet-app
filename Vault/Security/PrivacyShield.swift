import SwiftUI

/// Covers the app while it is inactive, so card details don't appear in the app switcher.
/// Uses its own window because sheets are drawn above the main view.
@MainActor
final class PrivacyShield {
    static let shared = PrivacyShield()
    private var window: UIWindow?

    func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }

        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = .white
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 48, weight: .medium)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let controller = UIViewController()
        controller.view.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.15, alpha: 1)
        controller.view.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
        ])

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}

/// Shows the lock screen over everything else, including open sheets.
/// The app stays loaded underneath, so locking doesn't throw away a half-filled form.
@MainActor
final class LockWindow {
    static let shared = LockWindow()
    private var window: UIWindow?

    /// Matches the window to the lock state. Before the first unlock `ContentView` shows the lock screen itself.
    func update() {
        let lockManager = LockManager.shared
        if lockManager.isLocked && lockManager.hasBeenUnlocked { show() } else { hide() }
    }

    private func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.windows.forEach { $0.endEditing(true) }

        let controller = UIHostingController(rootView: LockScreenView())
        controller.view.backgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.15, alpha: 1)

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .dark
        window.accessibilityViewIsModal = true
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
    }

    private func hide() {
        guard let window else { return }
        self.window = nil
        window.windowScene?.windows.first { $0 !== window && $0.windowLevel == .normal }?.makeKey()
        UIView.animate(withDuration: 0.25) {
            window.alpha = 0
        } completion: { _ in
            window.isHidden = true
        }
    }
}
