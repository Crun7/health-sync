import Foundation

/// Turns one day's samples into the daily summary and raw JSON documents. Pure: no HealthKit, no I/O.
struct DayBuilder: Sendable {
    let now: Date

    func build(_ input: DayInput) -> (DailySummary, RawDay) {
        let tz = input.timeZone
        let ts = { (d: Date) in JSONCoding.timestamp(d, in: tz) }
        let owned = { (start: Date, end: Date) in
            LocalDay.owning(start: start, end: end, timeZone: tz) == input.day
        }

        let quantities = input.quantities.filter { owned($0.start, $0.end) }
        let byMetric = Dictionary(grouping: quantities, by: \.type)
        let sessions = SleepSessions.group(input.sleep).mapValues { $0.filter { owned($0.start, $0.end) } }
        let workouts = input.workouts.filter { owned($0.start, $0.end) }.sorted { $0.start < $1.start }
        let mind = input.mind.filter { owned($0.time, $0.time) }.sorted { $0.time < $1.time }
        let complete = input.day < LocalDay(date: now, timeZone: tz)

        let workoutEntries = workouts.map {
            workout(for: $0, heartRates: byMetric[Metric.heartRate.rawValue] ?? [], ts: ts)
        }
        let mindEntries = mind.map {
            DailySummary.MindEntry(
                time: ts($0.time), kind: $0.kind, valence: $0.valence.r1,
                labels: $0.labels, associations: $0.associations)
        }

        var summary = DailySummary(
            date: input.day.string, timezone: tz.identifier, complete: complete, generatedAt: ts(now))
        summary.sleep = sleepSummaries(sessions, ts: ts).nilIfEmpty
        summary.heart = heart(byMetric)
        summary.activity = activity(input.totals)
        summary.workouts =
            workoutEntries.map {
                var w = $0
                w.hrSeries = nil
                return w
            }.nilIfEmpty
        summary.recovery = recovery(byMetric)
        summary.mind =
            DailySummary.Mind(mindfulMin: input.totals.mindfulMin?.r1, stateOfMind: mindEntries.nilIfEmpty)
            .nilIfEmpty
        summary.body = body(byMetric)

        let raw = RawDay(
            date: input.day.string, timezone: tz.identifier, complete: complete, generatedAt: ts(now),
            samples: byMetric.mapValues { samples in
                samples.sorted { $0.start < $1.start }.map {
                    RawDay.Sample(
                        start: ts($0.start), end: ts($0.end), value: $0.value, unit: $0.unit,
                        source: $0.source, device: $0.device)
                }
            },
            sleepStages: sessions.values.flatMap { $0 }.flatMap(\.samples).sorted { $0.start < $1.start }.map {
                RawDay.SleepStageEntry(start: ts($0.start), end: ts($0.end), stage: $0.stage, source: $0.source)
            },
            workouts: workoutEntries,
            stateOfMind: mindEntries)

        return (summary, raw)
    }

    // MARK: - Sleep

    private func sleepSummaries(
        _ sessions: [String: [SleepSession]], ts: (Date) -> String
    ) -> [String: DailySummary.SleepSummary] {
        sessions.compactMapValues { list in
            guard let main = list.max(by: { $0.asleepMin < $1.asleepMin }) else { return nil }
            let naps = list.filter { $0 != main }.sorted { $0.start < $1.start }.map {
                DailySummary.Nap(start: ts($0.start), end: ts($0.end), asleepMin: $0.asleepMin.r1)
            }
            return DailySummary.SleepSummary(
                bedtime: ts(main.start), wake: ts(main.end),
                inBedMin: main.minutes[.inBed]?.r1, asleepMin: main.asleepMin.r1,
                deepMin: main.minutes[.deep]?.r1, coreMin: main.minutes[.core]?.r1,
                remMin: main.minutes[.rem]?.r1, awakeMin: main.minutes[.awake]?.r1,
                naps: naps.nilIfEmpty)
        }
    }

    // MARK: - Measurements

    private func heart(_ m: [String: [QuantitySample]]) -> DailySummary.Heart? {
        DailySummary.Heart(
            restingBpm: lastPerSource(m[.restingHeartRate]),
            hrvSdnnMs: statsPerSource(m[.heartRateVariabilitySDNN]),
            walkingAvgBpm: lastPerSource(m[.walkingHeartRateAverage]),
            hrBpm: statsPerSource(m[.heartRate])
        ).nilIfEmpty
    }

    private func recovery(_ m: [String: [QuantitySample]]) -> DailySummary.Recovery? {
        DailySummary.Recovery(
            respiratoryRate: avgPerSource(m[.respiratoryRate]),
            spo2Pct: statsPerSource(m[.oxygenSaturation]),
            wristTempC: lastPerSource(m[.appleSleepingWristTemperature]),
            bodyTempC: lastPerSource(m[.bodyTemperature]),
            vo2max: last(m[.vo2Max]),
            hrRecovery1minBpm: last(m[.heartRateRecoveryOneMinute]),
            breathingDisturbances: last(m[.sleepingBreathingDisturbances])
        ).nilIfEmpty
    }

    private func body(_ m: [String: [QuantitySample]]) -> DailySummary.Body? {
        DailySummary.Body(
            weightKg: last(m[.bodyMass]), bodyFatPct: last(m[.bodyFatPercentage]),
            leanMassKg: last(m[.leanBodyMass]), bmi: last(m[.bodyMassIndex])
        ).nilIfEmpty
    }

    private func activity(_ t: DayTotals) -> DailySummary.Activity? {
        DailySummary.Activity(
            steps: t.steps?.rounded(), activeKcal: t.activeKcal?.rounded(), basalKcal: t.basalKcal?.rounded(),
            exerciseMin: t.exerciseMin?.rounded(), standHours: t.standHours?.rounded(),
            distanceKm: t.distanceKm?.r1, flights: t.flights?.rounded()
        ).nilIfEmpty
    }

    // MARK: - Workouts

    private func workout(for w: WorkoutSample, heartRates: [QuantitySample], ts: (Date) -> String)
        -> DailySummary.Workout
    {
        // Prefer HR from the workout's own source; fall back to any source (e.g. a third-party
        // workout app logging while the watch records heart rate).
        let inWindow = heartRates.filter { $0.start >= w.start && $0.start <= w.end }
        let sameSource = inWindow.filter { $0.source == w.source }
        let hr = (sameSource.isEmpty ? inWindow : sameSource).sorted { $0.start < $1.start }
        let values = hr.map(\.value)
        return DailySummary.Workout(
            type: w.type, start: ts(w.start), end: ts(w.end),
            durationMin: (w.end.timeIntervalSince(w.start) / 60).r1,
            avgBpm: values.isEmpty ? nil : (values.reduce(0, +) / Double(values.count)).r1,
            maxBpm: values.max()?.r1,
            kcal: w.kcal?.rounded(), distanceKm: w.distanceKm.map(\.r1), source: w.source,
            hrSeries: hr.isEmpty ? nil : hr.map { DailySummary.HRPoint(t: ts($0.start), bpm: $0.value.r1) })
    }

    // MARK: - Helpers

    private func bySource(_ samples: [QuantitySample]?) -> [String: [QuantitySample]] {
        Dictionary(grouping: samples ?? [], by: \.source)
    }

    private func statsPerSource(_ samples: [QuantitySample]?) -> [String: DailySummary.Stats]? {
        bySource(samples).mapValues { list in
            let v = list.map(\.value)
            return DailySummary.Stats(
                avg: (v.reduce(0, +) / Double(v.count)).r1, min: v.min()!.r1, max: v.max()!.r1, n: v.count)
        }.nilIfEmpty
    }

    private func avgPerSource(_ samples: [QuantitySample]?) -> [String: Double]? {
        bySource(samples).mapValues { list in (list.map(\.value).reduce(0, +) / Double(list.count)).r1 }.nilIfEmpty
    }

    private func lastPerSource(_ samples: [QuantitySample]?) -> [String: Double]? {
        bySource(samples).compactMapValues { last($0) }.nilIfEmpty
    }

    private func last(_ samples: [QuantitySample]?) -> Double? {
        samples?.max(by: { $0.end < $1.end })?.value.r1
    }
}

extension Dictionary where Key == String, Value == [QuantitySample] {
    fileprivate subscript(metric: Metric) -> [QuantitySample]? { self[metric.rawValue] }
}

extension Collection {
    fileprivate var nilIfEmpty: Self? { isEmpty ? nil : self }
}

/// Lets a section struct collapse to nil when none of its fields are set.
private protocol EmptyCheckable: Encodable {}
extension EmptyCheckable {
    var nilIfEmpty: Self? {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return data == Data("{}".utf8) ? nil : self
    }
}
extension DailySummary.Heart: EmptyCheckable {}
extension DailySummary.Recovery: EmptyCheckable {}
extension DailySummary.Body: EmptyCheckable {}
extension DailySummary.Activity: EmptyCheckable {}
extension DailySummary.Mind: EmptyCheckable {}
