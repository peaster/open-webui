import SwiftUI

/// App settings with a Claude-like "Connected Apps" toggle for Apple Health.
struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var healthKitManager: HealthKitManager

    @State private var syncService: HealthSyncService?
    @State private var editedURL = ""
    @State private var editedToken = ""
    @State private var showingResetAlert = false
    @State private var showingDisconnectAlert = false

    var body: some View {
        NavigationStack {
            Form {
                // ===== Connected Apps (the main feature) =====
                connectedAppsSection

                // ===== Server Connection =====
                Section("Server") {
                    HStack {
                        Text("Status")
                        Spacer()
                        HStack(spacing: 6) {
                            Circle()
                                .fill(appState.isConnected ? .green : .red)
                                .frame(width: 8, height: 8)
                            Text(appState.isConnected ? "Connected" : "Disconnected")
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("URL") {
                        Text(appState.serverURL.isEmpty ? "Not set" : appState.serverURL)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    NavigationLink("Edit Connection") {
                        serverEditView
                    }
                }

                // ===== Health Data Types (only when connected) =====
                if appState.healthConnected {
                    Section {
                        Stepper("Data period: \(appState.healthContextDays) days",
                                value: $appState.healthContextDays,
                                in: 1...90)

                        NavigationLink("Data Types (\(healthKitManager.enabledTypes.count))") {
                            dataTypeSelectionView
                        }
                    } header: {
                        Text("Health Settings")
                    } footer: {
                        Text("Choose which metrics are shared and how many days of history to include.")
                    }
                }

                // ===== Advanced =====
                Section {
                    Button("Reset Onboarding", role: .destructive) {
                        showingResetAlert = true
                    }
                } header: {
                    Text("Advanced")
                }
            }
            .navigationTitle("Settings")
            .alert("Reset Onboarding?", isPresented: $showingResetAlert) {
                Button("Reset", role: .destructive) {
                    appState.hasCompletedOnboarding = false
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will show the setup flow again. Your settings will be preserved.")
            }
            .alert("Disconnect Apple Health?", isPresented: $showingDisconnectAlert) {
                Button("Disconnect", role: .destructive) {
                    disconnectHealth()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your health data will be cleared from the server. You can reconnect at any time.")
            }
            .onAppear {
                if syncService == nil {
                    syncService = HealthSyncService(appState: appState, healthKitManager: healthKitManager)
                }
            }
            .task {
                await appState.checkConnection()
                // Auto-discover the tool when settings appear
                if appState.isConnected {
                    await syncService?.discoverTool()
                }
            }
        }
    }

    // MARK: - Connected Apps Section (Claude-like)

    private var connectedAppsSection: some View {
        Section {
            // Apple Health toggle row
            HStack(spacing: 14) {
                // Health icon
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.red.gradient)
                        .frame(width: 36, height: 36)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Health")
                        .font(.body)
                    if appState.healthConnected {
                        if syncService?.toolFound == false {
                            Text("Tool not found on server")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else if let lastSync = syncService?.lastSyncDate {
                            Text("Last synced \(lastSync, style: .relative) ago")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Connected")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    } else {
                        Text("Not connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { appState.healthConnected },
                    set: { newValue in
                        if newValue {
                            connectHealth()
                        } else {
                            showingDisconnectAlert = true
                        }
                    }
                ))
                .labelsHidden()
            }
            .padding(.vertical, 4)

            // Sync button (when connected)
            if appState.healthConnected {
                Button {
                    Task { await syncService?.sync() }
                } label: {
                    HStack {
                        if syncService?.isSyncing == true {
                            ProgressView()
                                .scaleEffect(0.8)
                                .padding(.trailing, 4)
                            Text("Syncing...")
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Sync Now")
                        }
                    }
                }
                .disabled(syncService?.isSyncing == true)

                if let error = syncService?.syncError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text("Connected Apps")
        } footer: {
            if appState.healthConnected {
                if syncService?.toolFound == false {
                    Text("The HealthKit tool was not found on your Open WebUI server. To set it up:\n1. Go to Workspace > Tools > Create Tool\n2. Paste the healthkit_tool.py contents and save with ID \"healthkit\"\n3. Return here and tap Sync Now")
                } else {
                    Text("Open WebUI can reference your health and fitness data when you ask health-related questions. Your data is synced to your tool's UserValves on your server. Enable the HealthKit tool in your chat for the LLM to access this data.")
                }
            } else {
                Text("Connect Apple Health to let the AI reference your health and fitness data during conversations. Requires the HealthKit tool to be installed on your Open WebUI server.")
            }
        }
    }

    // MARK: - Connect / Disconnect

    private func connectHealth() {
        healthKitManager.requestAuthorization()
        appState.healthConnected = true

        // Trigger initial sync
        Task {
            // Small delay to let HealthKit auth complete
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            await syncService?.sync()
        }
    }

    private func disconnectHealth() {
        appState.healthConnected = false

        // Clear health data on server
        Task {
            await syncService?.deleteRemoteData()
        }
    }

    // MARK: - Server Edit View

    private var serverEditView: some View {
        Form {
            Section {
                TextField("https://your-server.com", text: $editedURL)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } header: {
                Text("Server URL")
            }

            Section {
                SecureField("API Token", text: $editedToken)
                    .textContentType(.password)
            } header: {
                Text("API Token")
            } footer: {
                Text("Generate a token in Open WebUI: Settings > Account > API Keys.")
            }

            Section {
                Button("Save & Test Connection") {
                    saveConnection()
                }
                .disabled(editedURL.isEmpty || editedToken.isEmpty)
            }
        }
        .navigationTitle("Edit Connection")
        .onAppear {
            editedURL = appState.serverURL
            editedToken = appState.apiToken
        }
    }

    private func saveConnection() {
        var normalized = editedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.hasPrefix("http://") && !normalized.hasPrefix("https://") {
            normalized = "https://" + normalized
        }
        if normalized.hasSuffix("/") {
            normalized = String(normalized.dropLast())
        }

        appState.serverURL = normalized
        appState.apiToken = editedToken.trimmingCharacters(in: .whitespacesAndNewlines)

        // Clear cached tool ID since server changed
        appState.healthkitToolId = ""

        Task {
            await appState.checkConnection()
            // Re-discover tool on new server
            if appState.isConnected {
                await syncService?.discoverTool()
            }
        }
    }

    // MARK: - Data Type Selection

    private var dataTypeSelectionView: some View {
        List {
            let categories = Dictionary(grouping: HealthDataType.allCases) { $0.category }

            ForEach(categories.keys.sorted(), id: \.self) { category in
                Section(category) {
                    ForEach(categories[category] ?? []) { dataType in
                        Toggle(dataType.displayName, isOn: Binding(
                            get: { healthKitManager.enabledTypes.contains(dataType) },
                            set: { enabled in
                                if enabled {
                                    healthKitManager.enabledTypes.insert(dataType)
                                } else {
                                    healthKitManager.enabledTypes.remove(dataType)
                                }
                            }
                        ))
                    }
                }
            }

            Section {
                Button("Enable All") {
                    healthKitManager.enabledTypes = Set(HealthDataType.allCases)
                }
                Button("Disable All") {
                    healthKitManager.enabledTypes = []
                }
            }
        }
        .navigationTitle("Health Data Types")
    }
}
