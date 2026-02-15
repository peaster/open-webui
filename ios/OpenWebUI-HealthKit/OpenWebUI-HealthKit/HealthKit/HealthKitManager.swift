import Foundation
import HealthKit
import Combine

/// Manages all HealthKit authorization and data queries.
class HealthKitManager: ObservableObject {
    private let healthStore = HKHealthStore()

    @Published var isAuthorized = false
    @Published var isLoading = false
    @Published var latestSummary: HealthDataSummary?
    @Published var errorMessage: String?

    /// The set of data types the user has enabled for reading.
    @Published var enabledTypes: Set<HealthDataType> = Set(HealthDataType.allCases)

    // MARK: - Authorization

    /// Request HealthKit read authorization for all enabled data types.
    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "HealthKit is not available on this device."
            return
        }

        let readTypes: Set<HKObjectType> = Set(
            enabledTypes.compactMap { $0.hkObjectType }
        )

        healthStore.requestAuthorization(toShare: nil, read: readTypes) { [weak self] success, error in
            DispatchQueue.main.async {
                if success {
                    self?.isAuthorized = true
                    self?.errorMessage = nil
                } else {
                    self?.errorMessage = error?.localizedDescription ?? "Authorization denied."
                }
            }
        }
    }

    // MARK: - Data Fetching

    /// Fetch a summary of all enabled health metrics for the given number of days.
    func fetchSummary(days: Int = 7) async -> HealthDataSummary {
        await MainActor.run { isLoading = true }

        let endDate = Date()
        let startDate = Calendar.current.date(byAdding: .day, value: -days, to: endDate)!

        var metrics: [HealthMetric] = []

        for dataType in enabledTypes {
            if let metric = await fetchMetric(dataType: dataType, startDate: startDate, endDate: endDate) {
                metrics.append(metric)
            }
        }

        let summary = HealthDataSummary(
            generatedAt: Date(),
            periodDays: days,
            metrics: metrics.sorted { $0.category < $1.category }
        )

        await MainActor.run {
            self.latestSummary = summary
            self.isLoading = false
        }

        return summary
    }

    /// Fetch a single metric with statistics over the date range.
    private func fetchMetric(dataType: HealthDataType, startDate: Date, endDate: Date) async -> HealthMetric? {
        if dataType.isCategoryType {
            return await fetchCategoryMetric(dataType: dataType, startDate: startDate, endDate: endDate)
        }
        return await fetchQuantityMetric(dataType: dataType, startDate: startDate, endDate: endDate)
    }

    /// Fetch quantity-based metrics using HKStatisticsCollectionQuery.
    private func fetchQuantityMetric(dataType: HealthDataType, startDate: Date, endDate: Date) async -> HealthMetric? {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: dataType.rawValue)) else {
            return nil
        }

        return await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

            var options: HKStatisticsOptions
            if dataType.isCumulative {
                options = [.cumulativeSum]
            } else {
                options = [.discreteAverage, .discreteMin, .discreteMax]
            }

            let query = HKStatisticsQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: options
            ) { _, statistics, error in
                guard let statistics = statistics, error == nil else {
                    continuation.resume(returning: nil)
                    return
                }

                let unit = dataType.hkUnit
                var latest: Double?
                var average: Double?
                var min: Double?
                var max: Double?
                var total: Double?

                if dataType.isCumulative {
                    total = statistics.sumQuantity()?.doubleValue(for: unit)
                    latest = total
                } else {
                    average = statistics.averageQuantity()?.doubleValue(for: unit)
                    min = statistics.minimumQuantity()?.doubleValue(for: unit)
                    max = statistics.maximumQuantity()?.doubleValue(for: unit)
                    latest = statistics.mostRecentQuantity()?.doubleValue(for: unit)
                }

                let hasData = (total != nil || average != nil || latest != nil)
                guard hasData else {
                    continuation.resume(returning: nil)
                    return
                }

                let metric = HealthMetric(
                    id: dataType.rawValue,
                    displayName: dataType.displayName,
                    category: dataType.category,
                    unit: dataType.unit,
                    latest: latest,
                    average: average,
                    min: min,
                    max: max,
                    total: total,
                    sampleCount: 1,
                    dataPoints: nil
                )

                continuation.resume(returning: metric)
            }

            healthStore.execute(query)
        }
    }

    /// Fetch category-based metrics (e.g., sleep analysis).
    private func fetchCategoryMetric(dataType: HealthDataType, startDate: Date, endDate: Date) async -> HealthMetric? {
        guard let categoryType = HKCategoryType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: dataType.rawValue)) else {
            return nil
        }

        return await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)
            let sortDescriptor = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)

            let query = HKSampleQuery(
                sampleType: categoryType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sortDescriptor]
            ) { _, samples, error in
                guard let samples = samples, error == nil, !samples.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }

                if dataType == .sleepAnalysis {
                    let metric = self.processSleepSamples(samples, dataType: dataType)
                    continuation.resume(returning: metric)
                } else if dataType == .standHours {
                    let metric = self.processStandHourSamples(samples, dataType: dataType)
                    continuation.resume(returning: metric)
                } else {
                    continuation.resume(returning: nil)
                }
            }

            healthStore.execute(query)
        }
    }

    /// Process sleep analysis samples into total hours.
    private func processSleepSamples(_ samples: [HKSample], dataType: HealthDataType) -> HealthMetric? {
        let categorySamples = samples.compactMap { $0 as? HKCategorySample }

        // Filter for actual sleep (not "in bed")
        let asleepSamples = categorySamples.filter { sample in
            if #available(iOS 16.0, *) {
                return sample.value != HKCategoryValueSleepAnalysis.inBed.rawValue
            } else {
                return sample.value == HKCategoryValueSleepAnalysis.asleep.rawValue
            }
        }

        guard !asleepSamples.isEmpty else { return nil }

        let totalSeconds = asleepSamples.reduce(0.0) { sum, sample in
            sum + sample.endDate.timeIntervalSince(sample.startDate)
        }

        // Group by night to get per-night averages
        let calendar = Calendar.current
        let nightGroups = Dictionary(grouping: asleepSamples) { sample in
            calendar.startOfDay(for: sample.startDate)
        }

        let nightlyHours = nightGroups.map { (_, samples) in
            samples.reduce(0.0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 3600.0
        }

        let avgHours = nightlyHours.reduce(0, +) / Double(nightlyHours.count)
        let minHours = nightlyHours.min() ?? 0
        let maxHours = nightlyHours.max() ?? 0

        return HealthMetric(
            id: dataType.rawValue,
            displayName: dataType.displayName,
            category: dataType.category,
            unit: dataType.unit,
            latest: nightlyHours.first,
            average: avgHours,
            min: minHours,
            max: maxHours,
            total: totalSeconds / 3600.0,
            sampleCount: nightGroups.count,
            dataPoints: nil
        )
    }

    /// Process stand hour samples into daily count.
    private func processStandHourSamples(_ samples: [HKSample], dataType: HealthDataType) -> HealthMetric? {
        let categorySamples = samples.compactMap { $0 as? HKCategorySample }
        let stood = categorySamples.filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }

        guard !stood.isEmpty else { return nil }

        let calendar = Calendar.current
        let dayGroups = Dictionary(grouping: stood) { sample in
            calendar.startOfDay(for: sample.startDate)
        }

        let dailyCounts = dayGroups.map { Double($0.value.count) }
        let avg = dailyCounts.reduce(0, +) / Double(dailyCounts.count)

        return HealthMetric(
            id: dataType.rawValue,
            displayName: dataType.displayName,
            category: dataType.category,
            unit: "hrs/day",
            latest: dailyCounts.first,
            average: avg,
            min: dailyCounts.min(),
            max: dailyCounts.max(),
            total: nil,
            sampleCount: dayGroups.count,
            dataPoints: nil
        )
    }

    // MARK: - Daily Data Points

    /// Fetch daily data points for a specific metric (useful for charts).
    func fetchDailyDataPoints(dataType: HealthDataType, days: Int = 30) async -> [HealthDataPoint] {
        guard !dataType.isCategoryType,
              let quantityType = HKQuantityType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: dataType.rawValue)) else {
            return []
        }

        let calendar = Calendar.current
        let endDate = Date()
        let startDate = calendar.date(byAdding: .day, value: -days, to: endDate)!
        let interval = DateComponents(day: 1)
        let anchorDate = calendar.startOfDay(for: startDate)

        return await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate, options: .strictStartDate)

            let options: HKStatisticsOptions = dataType.isCumulative ? .cumulativeSum : .discreteAverage

            let query = HKStatisticsCollectionQuery(
                quantityType: quantityType,
                quantitySamplePredicate: predicate,
                options: options,
                anchorDate: anchorDate,
                intervalComponents: interval
            )

            query.initialResultsHandler = { _, collection, error in
                guard let collection = collection, error == nil else {
                    continuation.resume(returning: [])
                    return
                }

                var dataPoints: [HealthDataPoint] = []
                let unit = dataType.hkUnit

                collection.enumerateStatistics(from: startDate, to: endDate) { statistics, _ in
                    let value: Double?
                    if dataType.isCumulative {
                        value = statistics.sumQuantity()?.doubleValue(for: unit)
                    } else {
                        value = statistics.averageQuantity()?.doubleValue(for: unit)
                    }

                    if let value = value {
                        dataPoints.append(HealthDataPoint(date: statistics.startDate, value: value))
                    }
                }

                continuation.resume(returning: dataPoints)
            }

            healthStore.execute(query)
        }
    }
}
