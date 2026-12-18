import Foundation

/// A continuous stretch of sleep from one source.
struct SleepSession: Equatable, Sendable {
    let source: String
    var start: Date
    var end: Date
    var minutes: [SleepStage: Double]
    var samples: [SleepSample]

    var asleepMin: Double {
        minutes.filter { $0.key.isAsleep }.values.reduce(0, +)
    }
}

enum SleepSessions {
    /// Groups samples per source; samples less than `maxGap` apart join one session.
    static func group(_ samples: [SleepSample], maxGap: TimeInterval = 60 * 60) -> [String: [SleepSession]] {
        Dictionary(grouping: samples, by: \.source).mapValues { sourceSamples in
            var sessions: [SleepSession] = []
            for sample in sourceSamples.sorted(by: { $0.start < $1.start }) {
                let minutes = sample.end.timeIntervalSince(sample.start) / 60
                if var current = sessions.last, sample.start.timeIntervalSince(current.end) < maxGap {
                    current.end = max(current.end, sample.end)
                    current.minutes[sample.stage, default: 0] += minutes
                    current.samples.append(sample)
                    sessions[sessions.count - 1] = current
                } else {
                    sessions.append(
                        SleepSession(
                            source: sample.source, start: sample.start, end: sample.end,
                            minutes: [sample.stage: minutes], samples: [sample]))
                }
            }
            return sessions
        }
    }
}
