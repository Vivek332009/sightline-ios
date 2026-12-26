import SwiftUI

@main
struct VivekcamApp: App {
    init() {
        if ProcessInfo.processInfo.arguments.contains("-uitest-reset-defaults"),
           let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
            UserDefaults.standard.set(true, forKey: "hasCompletedOnboardingV2")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
