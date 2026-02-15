import SwiftUI

/// Onboarding flow: server configuration, HealthKit permissions, and welcome.
struct OnboardingView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var healthKitManager: HealthKitManager

    @State private var currentStep = 0
    @State private var serverURL = ""
    @State private var apiToken = ""
    @State private var isTestingConnection = false
    @State private var connectionError: String?

    var body: some View {
        NavigationStack {
            TabView(selection: $currentStep) {
                // Step 1: Welcome
                welcomeStep
                    .tag(0)

                // Step 2: Server Configuration
                serverConfigStep
                    .tag(1)

                // Step 3: HealthKit Authorization
                healthKitStep
                    .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
        }
    }

    // MARK: - Welcome Step

    private var welcomeStep: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "heart.text.clipboard")
                .font(.system(size: 72))
                .foregroundStyle(.red.gradient)

            Text("Open WebUI + HealthKit")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)

            Text("Chat with AI about your health data. Your HealthKit data is read on-device and shared only with your self-hosted Open WebUI server.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Spacer()

            Button {
                withAnimation { currentStep = 1 }
            } label: {
                Text("Get Started")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
    }

    // MARK: - Server Config Step

    private var serverConfigStep: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "server.rack")
                .font(.system(size: 48))
                .foregroundStyle(.blue.gradient)

            Text("Connect to Open WebUI")
                .font(.title2.bold())

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Server URL")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("https://your-server.com", text: $serverURL)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("API Token")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("Paste your API token", text: $apiToken)
                        .textFieldStyle(.roundedBorder)
                        .textContentType(.password)
                }

                Text("Find your API token in Open WebUI under Settings > Account > API Keys.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 32)

            if let error = connectionError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 32)
            }

            Spacer()

            Button {
                testAndSaveConnection()
            } label: {
                Group {
                    if isTestingConnection {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Test & Connect")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
                .background(canConnect ? .blue : .gray)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(!canConnect || isTestingConnection)
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
    }

    private var canConnect: Bool {
        !serverURL.isEmpty && !apiToken.isEmpty
    }

    private func testAndSaveConnection() {
        isTestingConnection = true
        connectionError = nil

        // Normalize the URL
        var normalized = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.hasPrefix("http://") && !normalized.hasPrefix("https://") {
            normalized = "https://" + normalized
        }
        if normalized.hasSuffix("/") {
            normalized = String(normalized.dropLast())
        }

        appState.serverURL = normalized
        appState.apiToken = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            await appState.checkConnection()

            await MainActor.run {
                isTestingConnection = false
                if appState.isConnected {
                    withAnimation { currentStep = 2 }
                } else {
                    connectionError = "Could not connect. Check the URL and token."
                }
            }
        }
    }

    // MARK: - HealthKit Step

    private var healthKitStep: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "heart.fill")
                .font(.system(size: 48))
                .foregroundStyle(.red.gradient)

            Text("Enable HealthKit")
                .font(.title2.bold())

            Text("Grant access to your health data so the AI can provide personalized insights. You control exactly which data types are shared.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if healthKitManager.isAuthorized {
                Label("HealthKit Authorized", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            }

            if let error = healthKitManager.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 32)
            }

            Spacer()

            VStack(spacing: 12) {
                if !healthKitManager.isAuthorized {
                    Button {
                        healthKitManager.requestAuthorization()
                    } label: {
                        Text("Authorize HealthKit")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(.red)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }

                Button {
                    appState.hasCompletedOnboarding = true
                } label: {
                    Text(healthKitManager.isAuthorized ? "Continue" : "Skip for Now")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(healthKitManager.isAuthorized ? .blue : .gray.opacity(0.3))
                        .foregroundStyle(healthKitManager.isAuthorized ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
    }
}
