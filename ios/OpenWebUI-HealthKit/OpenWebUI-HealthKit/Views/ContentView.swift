import SwiftUI

/// Root view that routes between onboarding and the main app.
struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var healthKitManager: HealthKitManager

    var body: some View {
        Group {
            if !appState.hasCompletedOnboarding {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .task {
            if appState.isConfigured {
                await appState.checkConnection()
            }
        }
    }
}
