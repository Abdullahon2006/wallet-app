import SwiftUI
import SwiftData

/// The main entry point for the Vault app.
@main
struct VaultApp: App {
    @State private var lockManager = LockManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            CardItem.self,
            Category.self,
        ])

        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false
        )

        do {
            let container = try ModelContainer(for: schema, configurations: [modelConfiguration])

            Self.protectStore(modelConfiguration.url)
            return container
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    private static func protectStore(_ storeURL: URL) {
        do {
            try StoreProtection.apply(to: storeURL.deletingLastPathComponent())
        } catch {
            print("[Vault] Could not protect the store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(lockManager)
        }
        .modelContainer(sharedModelContainer)
        .onChange(of: scenePhase) { oldPhase, newPhase in
            switch newPhase {
            case .background:
                lockManager.appDidEnterBackground()
                LockWindow.shared.update()
                // Cover files created since launch
                if let storeURL = sharedModelContainer.configurations.first?.url {
                    Self.protectStore(storeURL)
                }
            case .active:
                lockManager.appDidBecomeActive()
                // Before the shield goes, so that nothing shows in between
                LockWindow.shared.update()
                PrivacyShield.shared.hide()
            case .inactive:
                // The lock screen shows nothing private, and Face ID makes the app inactive while it is up
                if !lockManager.isLocked { PrivacyShield.shared.show() }
            @unknown default:
                break
            }
        }
    }
}
