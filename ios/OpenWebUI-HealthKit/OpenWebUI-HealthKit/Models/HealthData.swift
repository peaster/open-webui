import Foundation
import HealthKit

/// Represents a collection of health metrics ready for serialization.
struct HealthDataSummary: Codable {
    let generatedAt: Date
    let periodDays: Int
    let metrics: [HealthMetric]

    /// Produces a natural-language summary suitable for LLM context injection.
    func asContextString() -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium

        var lines = [
            "=== HealthKit Data Summary ===",
            "Period: Last \(periodDays) days (as of \(dateFormatter.string(from: generatedAt)))",
            ""
        ]

        let grouped = Dictionary(grouping: metrics) { $0.category }

        for (category, metrics) in grouped.sorted(by: { $0.key < $1.key }) {
            lines.append("[\(category)]")
            for metric in metrics {
                if let avg = metric.average {
                    lines.append("  \(metric.displayName): avg \(formatValue(avg, unit: metric.unit)), min \(formatValue(metric.min ?? avg, unit: metric.unit)), max \(formatValue(metric.max ?? avg, unit: metric.unit))")
                } else if let total = metric.total {
                    lines.append("  \(metric.displayName): \(formatValue(total, unit: metric.unit)) total")
                } else if let latest = metric.latest {
                    lines.append("  \(metric.displayName): \(formatValue(latest, unit: metric.unit)) (latest)")
                }
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    private func formatValue(_ value: Double, unit: String) -> String {
        if value == value.rounded() {
            return "\(Int(value)) \(unit)"
        }
        return String(format: "%.1f %@", value, unit)
    }
}

/// A single health metric with optional statistical values.
struct HealthMetric: Codable, Identifiable {
    let id: String
    let displayName: String
    let category: String
    let unit: String
    let latest: Double?
    let average: Double?
    let min: Double?
    let max: Double?
    let total: Double?
    let sampleCount: Int
    let dataPoints: [HealthDataPoint]?
}

/// An individual data point with timestamp.
struct HealthDataPoint: Codable {
    let date: Date
    let value: Double
}

/// Defines which HealthKit data types the app can request.
enum HealthDataType: String, CaseIterable, Identifiable {
    // Activity
    case steps = "HKQuantityTypeIdentifierStepCount"
    case activeEnergy = "HKQuantityTypeIdentifierActiveEnergyBurned"
    case exerciseMinutes = "HKQuantityTypeIdentifierAppleExerciseTime"
    case standHours = "HKCategoryTypeIdentifierAppleStandHour"
    case distanceWalking = "HKQuantityTypeIdentifierDistanceWalkingRunning"
    case flightsClimbed = "HKQuantityTypeIdentifierFlightsClimbed"

    // Body Measurements
    case weight = "HKQuantityTypeIdentifierBodyMass"
    case height = "HKQuantityTypeIdentifierHeight"
    case bmi = "HKQuantityTypeIdentifierBodyMassIndex"
    case bodyFat = "HKQuantityTypeIdentifierBodyFatPercentage"

    // Vitals
    case heartRate = "HKQuantityTypeIdentifierHeartRate"
    case restingHeartRate = "HKQuantityTypeIdentifierRestingHeartRate"
    case hrv = "HKQuantityTypeIdentifierHeartRateVariabilitySDNN"
    case bloodOxygen = "HKQuantityTypeIdentifierOxygenSaturation"
    case respiratoryRate = "HKQuantityTypeIdentifierRespiratoryRate"
    case bloodPressureSystolic = "HKQuantityTypeIdentifierBloodPressureSystolic"
    case bloodPressureDiastolic = "HKQuantityTypeIdentifierBloodPressureDiastolic"

    // Sleep
    case sleepAnalysis = "HKCategoryTypeIdentifierSleepAnalysis"

    // Nutrition
    case dietaryEnergy = "HKQuantityTypeIdentifierDietaryEnergyConsumed"
    case dietaryProtein = "HKQuantityTypeIdentifierDietaryProtein"
    case dietaryCarbs = "HKQuantityTypeIdentifierDietaryCarbohydrates"
    case dietaryFat = "HKQuantityTypeIdentifierDietaryFatTotal"
    case dietaryWater = "HKQuantityTypeIdentifierDietaryWater"
    case dietaryCaffeine = "HKQuantityTypeIdentifierDietaryCaffeine"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .steps: return "Steps"
        case .activeEnergy: return "Active Calories"
        case .exerciseMinutes: return "Exercise Minutes"
        case .standHours: return "Stand Hours"
        case .distanceWalking: return "Walking/Running Distance"
        case .flightsClimbed: return "Flights Climbed"
        case .weight: return "Weight"
        case .height: return "Height"
        case .bmi: return "BMI"
        case .bodyFat: return "Body Fat %"
        case .heartRate: return "Heart Rate"
        case .restingHeartRate: return "Resting Heart Rate"
        case .hrv: return "Heart Rate Variability"
        case .bloodOxygen: return "Blood Oxygen"
        case .respiratoryRate: return "Respiratory Rate"
        case .bloodPressureSystolic: return "Blood Pressure (Systolic)"
        case .bloodPressureDiastolic: return "Blood Pressure (Diastolic)"
        case .sleepAnalysis: return "Sleep"
        case .dietaryEnergy: return "Calories Consumed"
        case .dietaryProtein: return "Protein"
        case .dietaryCarbs: return "Carbohydrates"
        case .dietaryFat: return "Fat"
        case .dietaryWater: return "Water"
        case .dietaryCaffeine: return "Caffeine"
        }
    }

    var category: String {
        switch self {
        case .steps, .activeEnergy, .exerciseMinutes, .standHours, .distanceWalking, .flightsClimbed:
            return "Activity"
        case .weight, .height, .bmi, .bodyFat:
            return "Body Measurements"
        case .heartRate, .restingHeartRate, .hrv, .bloodOxygen, .respiratoryRate,
             .bloodPressureSystolic, .bloodPressureDiastolic:
            return "Vitals"
        case .sleepAnalysis:
            return "Sleep"
        case .dietaryEnergy, .dietaryProtein, .dietaryCarbs, .dietaryFat, .dietaryWater, .dietaryCaffeine:
            return "Nutrition"
        }
    }

    var unit: String {
        switch self {
        case .steps: return "steps"
        case .activeEnergy, .dietaryEnergy: return "kcal"
        case .exerciseMinutes: return "min"
        case .standHours: return "hrs"
        case .distanceWalking: return "km"
        case .flightsClimbed: return "flights"
        case .weight: return "kg"
        case .height: return "cm"
        case .bmi: return ""
        case .bodyFat: return "%"
        case .heartRate, .restingHeartRate: return "bpm"
        case .hrv: return "ms"
        case .bloodOxygen: return "%"
        case .respiratoryRate: return "breaths/min"
        case .bloodPressureSystolic, .bloodPressureDiastolic: return "mmHg"
        case .sleepAnalysis: return "hrs"
        case .dietaryProtein, .dietaryCarbs, .dietaryFat: return "g"
        case .dietaryWater: return "mL"
        case .dietaryCaffeine: return "mg"
        }
    }

    var hkUnit: HKUnit {
        switch self {
        case .steps, .flightsClimbed, .standHours: return .count()
        case .activeEnergy, .dietaryEnergy: return .kilocalorie()
        case .exerciseMinutes: return .minute()
        case .distanceWalking: return .meterUnit(with: .kilo)
        case .weight: return .gramUnit(with: .kilo)
        case .height: return .meterUnit(with: .centi)
        case .bmi: return .count()
        case .bodyFat, .bloodOxygen: return .percent()
        case .heartRate, .restingHeartRate: return HKUnit.count().unitDivided(by: .minute())
        case .hrv: return .secondUnit(with: .milli)
        case .respiratoryRate: return HKUnit.count().unitDivided(by: .minute())
        case .bloodPressureSystolic, .bloodPressureDiastolic: return .millimeterOfMercury()
        case .sleepAnalysis: return .hour()
        case .dietaryProtein, .dietaryCarbs, .dietaryFat: return .gram()
        case .dietaryWater: return .literUnit(with: .milli)
        case .dietaryCaffeine: return .gramUnit(with: .milli)
        }
    }

    /// Whether this type uses cumulative statistics (sum) vs discrete (avg/min/max).
    var isCumulative: Bool {
        switch self {
        case .steps, .activeEnergy, .exerciseMinutes, .distanceWalking, .flightsClimbed,
             .dietaryEnergy, .dietaryProtein, .dietaryCarbs, .dietaryFat, .dietaryWater, .dietaryCaffeine:
            return true
        default:
            return false
        }
    }

    /// Whether this is a category type (vs quantity type).
    var isCategoryType: Bool {
        switch self {
        case .sleepAnalysis, .standHours:
            return true
        default:
            return false
        }
    }

    var hkSampleType: HKSampleType? {
        if isCategoryType {
            return HKCategoryType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: rawValue))
        }
        return HKQuantityType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: rawValue))
    }

    var hkObjectType: HKObjectType? {
        return hkSampleType
    }
}
