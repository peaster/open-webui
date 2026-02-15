import SwiftUI

/// Main app interface with tabs for Chat (WebView), Health Dashboard, and Settings.
struct MainTabView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            // Tab 1: Open WebUI in WKWebView
            OpenWebUIView()
                .ignoresSafeArea(edges: .bottom)
                .tabItem {
                    Label("Chat", systemImage: "bubble.left.and.bubble.right")
                }
                .tag(0)

            // Tab 2: Health Data Overview
            HealthDashboardView()
                .tabItem {
                    Label("Health", systemImage: "heart.text.clipboard")
                }
                .tag(1)

            // Tab 3: Settings
            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
                .tag(2)
        }
    }
}
