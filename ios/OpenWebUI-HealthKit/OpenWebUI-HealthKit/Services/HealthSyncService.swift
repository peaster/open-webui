import Foundation
import UIKit
import Combine

/// Syncs HealthKit data to the Open WebUI server via the tool UserValves API.
///
/// Discovery: GET /api/v1/tools/ to find a tool with "healthkit" in its ID or name.
/// Sync:      POST /api/v1/tools/id/{toolId}/valves/user/update
/// The payload matches the tool's UserValves schema: {"enabled": true, "health_data": {...}}
class HealthSyncService: ObservableObject {
    @Published var lastSyncDate: Date?
    @Published var isSyncing = false
    @Published var syncError: String?
    @Published var toolFound: Bool? // nil = not checked, true = found, false = not found

    private let appState: AppState
    private let healthKitManager: HealthKitManager

    init(appState: AppState, healthKitManager: HealthKitManager) {
        self.appState = appState
        self.healthKitManager = healthKitManager

        if let timestamp = UserDefaults.standard.object(forKey: "lastHealthSyncDate") as? Date {
            self.lastSyncDate = timestamp
        }

        // If we have a cached tool ID, assume found until proven otherwise
        if !appState.healthkitToolId.isEmpty {
            self.toolFound = true
        }
    }

    // MARK: - Tool Discovery

    /// Discover the HealthKit tool by scanning GET /api/v1/tools/ for a matching tool.
    /// Caches the tool ID in AppState on success.
    @discardableResult
    func discoverTool() async -> String? {
        guard let url = appState.baseURL?.appendingPathComponent("api/v1/tools/") else {
            await MainActor.run { toolFound = false }
            return nil
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer \(appState.apiToken)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let httpResponse = response as? HTTPURLResponse

            guard let statusCode = httpResponse?.statusCode, (200...299).contains(statusCode) else {
                await MainActor.run { toolFound = false }
                return nil
            }

            // Parse the tools list — each tool has "id" and "name" fields
            guard let tools = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                await MainActor.run { toolFound = false }
                return nil
            }

            // Look for a tool with "healthkit" in its ID or name
            for tool in tools {
                let toolId = (tool["id"] as? String) ?? ""
                let toolName = (tool["name"] as? String) ?? ""

                if toolId.lowercased().contains("healthkit") || toolName.lowercased().contains("healthkit") {
                    await MainActor.run {
                        appState.healthkitToolId = toolId
                        toolFound = true
                    }
                    return toolId
                }
            }

            // Not found
            await MainActor.run {
                appState.healthkitToolId = ""
                toolFound = false
            }
            return nil

        } catch {
            await MainActor.run { toolFound = false }
            return nil
        }
    }

    /// Get the tool ID, using cache or discovering if needed.
    private func resolveToolId() async -> String? {
        let cached = appState.healthkitToolId
        if !cached.isEmpty {
            return cached
        }
        return await discoverTool()
    }

    // MARK: - Sync

    /// Sync health data to the server via UserValves update.
    func sync() async {
        guard appState.isConfigured else {
            await MainActor.run { syncError = "Server not configured" }
            return
        }

        await MainActor.run {
            isSyncing = true
            syncError = nil
        }

        // 1. Resolve the tool ID
        guard let toolId = await resolveToolId() else {
            await MainActor.run {
                isSyncing = false
                syncError = "HealthKit tool not found on server. Install the HealthKit tool in Open WebUI first."
            }
            return
        }

        // 2. Fetch fresh health data from HealthKit
        let summary = await healthKitManager.fetchSummary(days: appState.healthContextDays)

        // 3. Encode summary, stripping dataPoints to keep payload small
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let summaryData = try? encoder.encode(summary),
              var summaryDict = try? JSONSerialization.jsonObject(with: summaryData) as? [String: Any] else {
            await MainActor.run {
                isSyncing = false
                syncError = "Failed to encode health data"
            }
            return
        }

        // Strip dataPoints from each metric
        if var metrics = summaryDict["metrics"] as? [[String: Any]] {
            for i in metrics.indices {
                metrics[i].removeValue(forKey: "dataPoints")
            }
            summaryDict["metrics"] = metrics
        }

        // 4. Build the UserValves payload
        let payload: [String: Any] = [
            "enabled": true,
            "health_data": summaryDict
        ]

        // 5. POST to /api/v1/tools/id/{toolId}/valves/user/update
        guard let url = appState.baseURL?.appendingPathComponent("api/v1/tools/id/\(toolId)/valves/user/update") else {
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
            let statusCode = httpResponse?.statusCode ?? 0

            if (200...299).contains(statusCode) {
                await MainActor.run {
                    lastSyncDate = Date()
                    UserDefaults.standard.set(lastSyncDate, forKey: "lastHealthSyncDate")
                    isSyncing = false
                    syncError = nil
                }
            } else if statusCode == 404 {
                // Tool ID might be stale — clear cache and retry once
                await MainActor.run {
                    appState.healthkitToolId = ""
                    toolFound = nil
                }
                if let newToolId = await discoverTool(), newToolId != toolId {
                    // Retry with the newly discovered tool
                    await MainActor.run { isSyncing = false }
                    await sync()
                } else {
                    await MainActor.run {
                        isSyncing = false
                        syncError = "HealthKit tool not found on server. Install the HealthKit tool in Open WebUI first."
                    }
                }
            } else {
                let body = String(data: data, encoding: .utf8) ?? "Unknown error"
                await MainActor.run {
                    isSyncing = false
                    syncError = "Server error \(statusCode): \(body)"
                }
            }
        } catch {
            await MainActor.run {
                isSyncing = false
                syncError = error.localizedDescription
            }
        }
    }

    // MARK: - Disconnect

    /// Clear health data on the server by posting empty health_data.
    func deleteRemoteData() async {
        guard let toolId = await resolveToolId() else { return }

        guard let url = appState.baseURL?.appendingPathComponent("api/v1/tools/id/\(toolId)/valves/user/update") else { return }

        let payload: [String: Any] = [
            "enabled": true,
            "health_data": [String: Any]()
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(appState.apiToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        _ = try? await URLSession.shared.data(for: request)

        await MainActor.run {
            lastSyncDate = nil
            UserDefaults.standard.removeObject(forKey: "lastHealthSyncDate")
        }
    }
}
