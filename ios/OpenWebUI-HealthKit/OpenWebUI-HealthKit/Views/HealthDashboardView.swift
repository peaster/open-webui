import SwiftUI

/// Displays a read-only overview of the user's HealthKit data.
struct HealthDashboardView: View {
    @EnvironmentObject var healthKitManager: HealthKitManager
    @EnvironmentObject var appState: AppState

    var body: some View {
        NavigationStack {
            Group {
                if healthKitManager.isLoading {
                    ProgressView("Loading health data...")
                } else if let summary = healthKitManager.latestSummary {
                    summaryList(summary)
                } else {
                    emptyState
                }
            }
            .navigationTitle("Health Data")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            _ = await healthKitManager.fetchSummary(days: appState.healthContextDays)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task {
            if healthKitManager.latestSummary == nil && healthKitManager.isAuthorized {
                _ = await healthKitManager.fetchSummary(days: appState.healthContextDays)
            }
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.slash")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("No Health Data")
                .font(.title3.bold())

            if !healthKitManager.isAuthorized {
                Text("Authorize HealthKit access in Settings to see your data here.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("Authorize HealthKit") {
                    healthKitManager.requestAuthorization()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Pull to refresh or tap the reload button.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(32)
    }

    // MARK: - Summary List

    private func summaryList(_ summary: HealthDataSummary) -> some View {
        List {
            let grouped = Dictionary(grouping: summary.metrics) { $0.category }

            ForEach(grouped.keys.sorted(), id: \.self) { category in
                Section(header: Text(category)) {
                    ForEach(grouped[category] ?? []) { metric in
                        metricRow(metric)
                    }
                }
            }

            Section {
                HStack {
                    Text("Period")
                    Spacer()
                    Text("Last \(summary.periodDays) days")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Last Updated")
                    Spacer()
                    Text(summary.generatedAt, style: .relative)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Info")
            }

            Section {
                Button {
                    copyContextToClipboard(summary)
                } label: {
                    Label("Copy Health Summary to Clipboard", systemImage: "doc.on.doc")
                }
            } footer: {
                Text("Paste this into a chat to give the AI context about your health data.")
            }
        }
    }

    // MARK: - Metric Row

    private func metricRow(_ metric: HealthMetric) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(metric.displayName)
                    .font(.body)
                Spacer()
                primaryValue(metric)
                    .font(.body.monospacedDigit().bold())
            }

            if let avg = metric.average, metric.min != nil || metric.max != nil {
                HStack(spacing: 12) {
                    if let min = metric.min {
                        Label(formatValue(min, unit: metric.unit), systemImage: "arrow.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Label(formatValue(avg, unit: metric.unit), systemImage: "equal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let max = metric.max {
                        Label(formatValue(max, unit: metric.unit), systemImage: "arrow.up")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func primaryValue(_ metric: HealthMetric) -> Text {
        if let total = metric.total {
            return Text(formatValue(total, unit: metric.unit))
        } else if let avg = metric.average {
            return Text(formatValue(avg, unit: metric.unit))
        } else if let latest = metric.latest {
            return Text(formatValue(latest, unit: metric.unit))
        }
        return Text("--")
    }

    private func formatValue(_ value: Double, unit: String) -> String {
        let formatted: String
        if value == value.rounded() && value < 100000 {
            formatted = "\(Int(value))"
        } else if value >= 100000 {
            formatted = String(format: "%.0f", value)
        } else {
            formatted = String(format: "%.1f", value)
        }
        return unit.isEmpty ? formatted : "\(formatted) \(unit)"
    }

    private func copyContextToClipboard(_ summary: HealthDataSummary) {
        UIPasteboard.general.string = summary.asContextString()
    }
}
