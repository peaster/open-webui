import SwiftUI

@main
struct OpenWebUIHealthKitApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var healthKitManager = HealthKitManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(healthKitManager)
                .onAppear {
                    if appState.healthConnected {
                        healthKitManager.requestAuthorization()
                    }
                }
        }
    }
}
