import Foundation

// Raw per-day JSON: every sample with its source, for detailed questions.

struct RawDay: Codable, Equatable, Sendable {
    var schemaVersion = 1
    var date: String
    var timezone: String
    var complete: Bool
    var generatedAt: String
    /// Keyed by metric short name, e.g. "heartRate".
    var samples: [String: [Sample]]
    var sleepStages: [SleepStageEntry]
    var workouts: [DailySummary.Workout]
    var stateOfMind: [DailySummary.MindEntry]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case date, timezone, complete
        case generatedAt = "generated_at"
        case samples
        case sleepStages = "sleep_stages"
        case workouts
        case stateOfMind = "state_of_mind"
    }

    struct Sample: Codable, Equatable, Sendable {
        var start: String
        var end: String
        var value: Double
        var unit: String
        var source: String
        var device: String?
    }

    struct SleepStageEntry: Codable, Equatable, Sendable {
        var start: String
        var end: String
        var stage: SleepStage
        var source: String
    }
}
