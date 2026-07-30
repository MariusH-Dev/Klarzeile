import SwiftUI

@main
struct KlarzeileApp: App {
    @State private var appModel = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(appModel)
        } label: {
            Label("Klarzeile", systemImage: appModel.statusSymbol)
        }
        .menuBarExtraStyle(.window)

        Window("Klarzeile einrichten", id: "onboarding") {
            OnboardingView()
                .environment(appModel)
        }
        .defaultLaunchBehavior(appModel.hasCompletedOnboarding ? .suppressed : .presented)
        .windowResizability(.contentSize)

        Settings {
            SettingsView()
                .environment(appModel)
        }
    }
}
