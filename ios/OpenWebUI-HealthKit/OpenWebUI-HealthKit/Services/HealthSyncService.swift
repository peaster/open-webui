import Foundation
import UIKit
import Combine

/// Syncs HealthKit data to the Open WebUI server via POST /api/v1/health/sync.
/// This is the bridge that makes on-device health data available to the LLM tool.
class HealthSyncService: ObservableObject {
    @Published var lastSyncDate: Date?
    @Published var isSyncing = false
    @Published var syncError: String?

    private let appState: AppState
    private let healthKitManager: HealthKitManager

    init(appState: AppState, healthKitManager: HealthKitManager) {
        self.appState = appState
        self.healthKitManager = healthKitManager

        // Restore last sync date
        if let timestamp = UserDefaults.standard.object(forKey: "lastHealthSyncDate") as? Date {
            self.lastSyncDate = timestamp
        }
    }

    /// Sync health data to the server. Called when the user toggles health on,
    /// or periodically in the background.
    func sync() async {
        guard appState.isConfigured else {
            await MainActor.run { syncError = "Server not configured" }
            return
        }

        await MainActor.run {
            isSyncing = true
            syncError = nil
        }

        // 1. Fetch fresh health data from HealthKit
        let summary = await healthKitManager.fetchSummary(days: appState.healthContextDays)

        // 2. Encode it
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let summaryData = try? encoder.encode(summary),
              let summaryDict = try? JSONSerialization.jsonObject(with: summaryData) as? [String: Any] else {
            await MainActor.run {
                isSyncing = false
                syncError = "Failed to encode health data"
            }
            return
        }

        // 3. Build the sync payload
        let payload: [String: Any] = [
            "data": summaryDict,
            "meta": [
                "source": "ios-healthkit-wrapper",
                "device": UIDevice.current.name,
                "os_version": UIDevice.current.systemVersion,
                "sync_date": ISO8601DateFormatter().string(from: Date()),
            ]
        ]

        // 4. POST to /api/v1/health/sync
        guard let url = appState.baseURL?.appendingPathComponent("api/v1/health/sync") else {
            await MainActor.run {
                isSyncing = false
                syncError = "Invalid server URL"
            }
            return
        }

        do {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.httpMethod = "POST"
            request.setValue("Bearer \(appState.apiToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)

            let (data, response) = try await URLSession.shared.data(for: request)
            let httpResponse = response as? HTTPURLResponse

            if let statusCode = httpResponse?.statusCode, (200...299).contains(statusCode) {
                await MainActor.run {
                    lastSyncDate = Date()
                    UserDefaults.standard.set(lastSyncDate, forKey: "lastHealthSyncDate")
                    isSyncing = false
                    syncError = nil
                }
            } else {
                let body = String(data: data, encoding: .utf8) ?? "Unknown error"
                await MainActor.run {
                    isSyncing = false
                    syncError = "Server error \(httpResponse?.statusCode ?? 0): \(body)"
                }
            }
        } catch {
            await MainActor.run {
                isSyncing = false
                syncError = error.localizedDescription
            }
        }
    }

    /// Delete health data from the server (when user disconnects).
    func deleteRemoteData() async {
        guard let url = appState.baseURL?.appendingPathComponent("api/v1/health") else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(appState.apiToken)", forHTTPHeaderField: "Authorization")

        _ = try? await URLSession.shared.data(for: request)

        await MainActor.run {
            lastSyncDate = nil
            UserDefaults.standard.removeObject(forKey: "lastHealthSyncDate")
        }
    }
}
