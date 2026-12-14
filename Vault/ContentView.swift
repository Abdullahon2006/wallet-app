import SwiftUI

/// Root view — gates access behind the lock screen, then shows the main tab view.
struct ContentView: View {
    @State private var lockManager = LockManager.shared
    @State private var selectedTab: Tab = .cards
    @State private var openedBackup: BackupFile?
    @State private var showOpenError = false

    enum Tab: String, CaseIterable {
        case cards = "Cards"
        case categories = "Categories"
        case settings = "Settings"

        var icon: String {
            switch self {
            case .cards:      return "creditcard.fill"
            case .categories: return "folder.fill"
            case .settings:   return "gearshape.fill"
            }
        }
    }

    var body: some View {
        ZStack {
            // Once unlocked, the app stays loaded and LockWindow covers it
            if !lockManager.hasBeenUnlocked {
                LockScreenView()
                    .transition(.opacity)
            } else {
                TabView(selection: $selectedTab) {
                    CardDeckView()
                        .tabItem {
                            Label(Tab.cards.rawValue, systemImage: Tab.cards.icon)
                        }
                        .tag(Tab.cards)

                    CategoriesListView()
                        .tabItem {
                            Label(Tab.categories.rawValue, systemImage: Tab.categories.icon)
                        }
                        .tag(Tab.categories)

                    SettingsView()
                        .tabItem {
                            Label(Tab.settings.rawValue, systemImage: Tab.settings.icon)
                        }
                        .tag(Tab.settings)
                }
                .tint(Color(hex: "#7C3AED"))
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: lockManager.hasBeenUnlocked)
        .onChange(of: lockManager.isLocked) { LockWindow.shared.update() }
        .preferredColorScheme(.dark)
        .onOpenURL { url in
            do {
                openedBackup = try BackupFile(contentsOf: url)
            } catch {
                showOpenError = true
            }
        }
        .sheet(isPresented: isShowingOpenedBackup) {
            ImportView(file: openedBackup)
        }
        .alert("Couldn't Open Backup", isPresented: $showOpenError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The file could not be read.")
        }
    }

    /// An opened backup waits until the app has been unlocked.
    private var isShowingOpenedBackup: Binding<Bool> {
        Binding(
            get: { openedBackup != nil && lockManager.hasBeenUnlocked },
            set: { if !$0 { openedBackup = nil } }
        )
    }
}
