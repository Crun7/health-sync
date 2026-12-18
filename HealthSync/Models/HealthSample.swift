import Foundation

// The boundary between HealthReader and DayBuilder. Nothing here depends on HealthKit,
// so DayBuilder can be tested with hand-built fixtures.

/// Short names for discrete metrics, matching the keys used in raw JSON.
enum Metric: String, CaseIterable, Sendable {
    case heartRate
    case restingHeartRate
    case heartRateVariabilitySDNN
    case walkingHeartRateAverage
    case heartRateRecoveryOneMinute
    case vo2Max
    case respiratoryRate
    case oxygenSaturation
    case appleSleepingWristTemperature
    case bodyTemperature
    case sleepingBreathingDisturbances
    case bodyMass
    case bodyFatPercentage
    case leanBodyMass
    case bodyMassIndex
}

struct QuantitySample: Codable, Equatable, Sendable {
    let type: String
    let start: Date
    let end: Date
    let value: Double
    let unit: String
    let source: String
    let device: String?
}

enum SleepStage: String, Codable, CaseIterable, Sendable {
    case inBed, asleepUnspecified, awake, core, deep, rem

    var isAsleep: Bool {
        switch self {
        case .core, .deep, .rem, .asleepUnspecified: true
        case .inBed, .awake: false
        }
    }
}

struct SleepSample: Codable, Equatable, Sendable {
    let start: Date
    let end: Date
    let stage: SleepStage
    let source: String
}

struct WorkoutSample: Codable, Equatable, Sendable {
    let type: String
    let start: Date
    let end: Date
    let kcal: Double?
    let distanceKm: Double?
    let source: String
}

struct MindSample: Codable, Equatable, Sendable {
    let time: Date
    let kind: String
    let valence: Double
    let labels: [String]
    let associations: [String]
}

/// Cumulative values for the day, already de-duplicated across sources by HealthKit.
struct DayTotals: Codable, Equatable, Sendable {
    var steps: Double?
    var activeKcal: Double?
    var basalKcal: Double?
    var exerciseMin: Double?
    var standHours: Double?
    var distanceKm: Double?
    var flights: Double?
    var mindfulMin: Double?
}

struct DayInput: Sendable {
    let day: LocalDay
    let timeZone: TimeZone
    let quantities: [QuantitySample]
    let sleep: [SleepSample]
    let workouts: [WorkoutSample]
    let mind: [MindSample]
    let totals: DayTotals
}
