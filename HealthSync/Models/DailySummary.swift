import Foundation

// Daily summary JSON. Absent data is nil and omitted from the output.
// Dictionaries keyed by source name keep each device's numbers separate.

struct DailySummary: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var date: String
    var timezone: String
    var complete: Bool
    var generatedAt: String
    var sleep: [String: SleepSummary]?
    var heart: Heart?
    var activity: Activity?
    var workouts: [Workout]?
    var recovery: Recovery?
    var mind: Mind?
    var body: Body?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case date, timezone, complete
        case generatedAt = "generated_at"
        case sleep, heart, activity, workouts, recovery, mind, body
    }

    struct Stats: Codable, Equatable, Sendable {
        var avg: Double
        var min: Double
        var max: Double
        var n: Int
    }

    struct SleepSummary: Codable, Equatable, Sendable {
        var bedtime: String
        var wake: String
        var inBedMin: Double?
        var asleepMin: Double
        var deepMin: Double?
        var coreMin: Double?
        var remMin: Double?
        var awakeMin: Double?
        var naps: [Nap]?

        enum CodingKeys: String, CodingKey {
            case bedtime, wake
            case inBedMin = "in_bed_min"
            case asleepMin = "asleep_min"
            case deepMin = "deep_min"
            case coreMin = "core_min"
            case remMin = "rem_min"
            case awakeMin = "awake_min"
            case naps
        }
    }

    struct Nap: Codable, Equatable, Sendable {
        var start: String
        var end: String
        var asleepMin: Double

        enum CodingKeys: String, CodingKey {
            case start, end
            case asleepMin = "asleep_min"
        }
    }

    struct Heart: Codable, Equatable, Sendable {
        var restingBpm: [String: Double]?
        var hrvSdnnMs: [String: Stats]?
        var walkingAvgBpm: [String: Double]?
        var hrBpm: [String: Stats]?

        enum CodingKeys: String, CodingKey {
            case restingBpm = "resting_bpm"
            case hrvSdnnMs = "hrv_sdnn_ms"
            case walkingAvgBpm = "walking_avg_bpm"
            case hrBpm = "hr_bpm"
        }
    }

    struct Activity: Codable, Equatable, Sendable {
        var steps: Double?
        var activeKcal: Double?
        var basalKcal: Double?
        var exerciseMin: Double?
        var standHours: Double?
        var distanceKm: Double?
        var flights: Double?

        enum CodingKeys: String, CodingKey {
            case steps
            case activeKcal = "active_kcal"
            case basalKcal = "basal_kcal"
            case exerciseMin = "exercise_min"
            case standHours = "stand_hours"
            case distanceKm = "distance_km"
            case flights
        }
    }

    struct HRPoint: Codable, Equatable, Sendable {
        var t: String
        var bpm: Double
    }

    struct Workout: Codable, Equatable, Sendable {
        var type: String
        var start: String
        var end: String
        var durationMin: Double
        var avgBpm: Double?
        var maxBpm: Double?
        var kcal: Double?
        var distanceKm: Double?
        var source: String
        /// Only filled in the raw file.
        var hrSeries: [HRPoint]?

        enum CodingKeys: String, CodingKey {
            case type, start, end
            case durationMin = "duration_min"
            case avgBpm = "avg_bpm"
            case maxBpm = "max_bpm"
            case kcal
            case distanceKm = "distance_km"
            case source
            case hrSeries = "hr_series"
        }
    }

    struct Recovery: Codable, Equatable, Sendable {
        var respiratoryRate: [String: Double]?
        var spo2Pct: [String: Stats]?
        var wristTempC: [String: Double]?
        var bodyTempC: [String: Double]?
        var vo2max: Double?
        var hrRecovery1minBpm: Double?
        var breathingDisturbances: Double?

        enum CodingKeys: String, CodingKey {
            case respiratoryRate = "respiratory_rate"
            case spo2Pct = "spo2_pct"
            case wristTempC = "wrist_temp_c"
            case bodyTempC = "body_temp_c"
            case vo2max
            case hrRecovery1minBpm = "hr_recovery_1min_bpm"
            case breathingDisturbances = "breathing_disturbances"
        }
    }

    struct MindEntry: Codable, Equatable, Sendable {
        var time: String
        var kind: String
        var valence: Double
        var labels: [String]
        var associations: [String]
    }

    struct Mind: Codable, Equatable, Sendable {
        var mindfulMin: Double?
        var stateOfMind: [MindEntry]?

        enum CodingKeys: String, CodingKey {
            case mindfulMin = "mindful_min"
            case stateOfMind = "state_of_mind"
        }
    }

    struct Body: Codable, Equatable, Sendable {
        var weightKg: Double?
        var bodyFatPct: Double?
        var leanMassKg: Double?
        var bmi: Double?

        enum CodingKeys: String, CodingKey {
            case weightKg = "weight_kg"
            case bodyFatPct = "body_fat_pct"
            case leanMassKg = "lean_mass_kg"
            case bmi
        }
    }
}
