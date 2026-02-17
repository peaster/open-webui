import SwiftUI
import Combine

/// Central application state managing server configuration and auth.
class AppState: ObservableObject {
    @AppStorage("serverURL") var serverURL: String = ""
    @AppStorage("apiToken") var apiToken: String = ""
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
    @AppStorage("healthContextDays") var healthContextDays: Int = 7

    /// Cached tool ID discovered from the server's tool list.
    @AppStorage("healthkitToolId") var healthkitToolId: String = ""

    /// The main toggle - like Claude's "Apple Health" connected app switch.
    @AppStorage("healthConnected") var healthConnected: Bool = false

    /// Whether the server connection is configured and reachable.
    @Published var isConnected: Bool = false

    var isConfigured: Bool {
        !serverURL.isEmpty && !apiToken.isEmpty
    }

    var baseURL: URL? {
        URL(string: serverURL)
    }

    /// Validate server connectivity by hitting the /health endpoint.
    func checkConnection() async {
        guard let url = baseURL?.appendingPathComponent("health") else {
            await MainActor.run { isConnected = false }
            return
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let httpResponse = response as? HTTPURLResponse
            await MainActor.run {
                isConnected = httpResponse?.statusCode == 200
            }
        } catch {
            await MainActor.run { isConnected = false }
        }
    }
}
