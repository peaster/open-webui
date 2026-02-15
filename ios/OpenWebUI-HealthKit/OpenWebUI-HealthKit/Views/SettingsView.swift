import SwiftUI

/// App settings: server config, HealthKit data type selection, and preferences.
struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var healthKitManager: HealthKitManager

    @State private var editedURL = ""
    @State private var editedToken = ""
    @State private var showingResetAlert = false

    var body: some View {
        NavigationStack {
            Form {
                // Server Connection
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

                // HealthKit Configuration
                Section("HealthKit") {
                    HStack {
                        Text("Authorization")
                        Spacer()
                        Text(healthKitManager.isAuthorized ? "Granted" : "Not Granted")
                            .foregroundStyle(healthKitManager.isAuthorized ? .green : .secondary)
                    }

                    if !healthKitManager.isAuthorized {
                        Button("Request Authorization") {
                            healthKitManager.requestAuthorization()
                        }
                    }

                    NavigationLink("Data Types (\(healthKitManager.enabledTypes.count))") {
                        dataTypeSelectionView
                    }
                }

                // Context Injection Settings
                Section {
                    Toggle("Auto-inject health context", isOn: $appState.autoInjectHealthContext)

                    Stepper("Period: \(appState.healthContextDays) days",
                            value: $appState.healthContextDays,
                            in: 1...90)
                } header: {
                    Text("AI Context")
                } footer: {
                    Text("When enabled, your health data summary is automatically available to the AI in each chat session.")
                }

                // About / Reset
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
                Text("This will show the setup flow again. Your server settings will be preserved.")
            }
            .task {
                await appState.checkConnection()
            }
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

        Task {
            await appState.checkConnection()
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
