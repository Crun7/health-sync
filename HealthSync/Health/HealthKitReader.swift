import HealthKit

final class HealthKitReader: HealthReader, @unchecked Sendable {
    // HKHealthStore is documented as thread-safe.
    private let store = HKHealthStore()

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw SyncError.healthUnavailable }
        try await store.requestAuthorization(toShare: [], read: HealthTypes.readTypes)
    }

    func dayInput(for day: LocalDay, timeZone: TimeZone) async throws -> DayInput {
        let start = day.start(in: timeZone)
        let end = day.end(in: timeZone)
        do {
            return DayInput(
                day: day, timeZone: timeZone,
                quantities: try await quantities(endingIn: start, end),
                // Sleep that ends today may have started yesterday evening.
                sleep: try await sleep(
                    endingIn: day.adding(days: -1).start(in: timeZone), day.adding(days: 1).end(in: timeZone)),
                workouts: try await workouts(endingIn: start, end),
                mind: try await stateOfMind(endingIn: start, end),
                totals: try await totals(start, end))
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            throw SyncError.healthLocked
        }
    }

    // MARK: - Queries

    private func endingIn(_ start: Date, _ end: Date) -> NSPredicate {
        NSPredicate(
            format: "%K >= %@ AND %K <= %@",
            HKPredicateKeyPathEndDate, start as NSDate, HKPredicateKeyPathEndDate, end as NSDate)
    }

    private func samples<T: HKSample>(_ type: HKSampleType, _ predicate: NSPredicate, as: T.Type) async throws
        -> [T]
    {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.sample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await descriptor.result(for: store).compactMap { $0 as? T }
    }

    private func quantities(endingIn start: Date, _ end: Date) async throws -> [QuantitySample] {
        var result: [QuantitySample] = []
        for entry in HealthTypes.discrete {
            let found = try await samples(entry.type, endingIn(start, end), as: HKQuantitySample.self)
            result += found.map {
                QuantitySample(
                    type: entry.metric.rawValue, start: $0.startDate, end: $0.endDate,
                    value: $0.quantity.doubleValue(for: entry.unit) * entry.scale, unit: entry.label,
                    source: sourceName($0), device: $0.device?.name.map(clean))
            }
        }
        return result
    }

    private func sleep(endingIn start: Date, _ end: Date) async throws -> [SleepSample] {
        try await samples(HealthTypes.sleepType, endingIn(start, end), as: HKCategorySample.self).compactMap {
            guard let stage = HealthTypes.sleepStage($0.value) else { return nil }
            return SleepSample(start: $0.startDate, end: $0.endDate, stage: stage, source: sourceName($0))
        }
    }

    private func workouts(endingIn start: Date, _ end: Date) async throws -> [WorkoutSample] {
        let distanceTypes: [HKQuantityTypeIdentifier] = [
            .distanceWalkingRunning, .distanceCycling, .distanceSwimming,
        ]
        return try await samples(HealthTypes.workoutType, endingIn(start, end), as: HKWorkout.self).map { w in
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(
                for: .kilocalorie())
            let km = distanceTypes.lazy
                .compactMap {
                    w.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
                }
                .first
            return WorkoutSample(
                type: w.workoutActivityType.jsonName, start: w.startDate, end: w.endDate,
                kcal: kcal, distanceKm: km, source: sourceName(w))
        }
    }

    private func stateOfMind(endingIn start: Date, _ end: Date) async throws -> [MindSample] {
        try await samples(HealthTypes.stateOfMindType, endingIn(start, end), as: HKStateOfMind.self).map {
            MindSample(
                time: $0.startDate, kind: $0.kind.jsonName, valence: $0.valence,
                labels: $0.labels.map(\.jsonName), associations: $0.associations.map(\.jsonName))
        }
    }

    /// Normalize non-breaking spaces in device names so source keys are consistent.
    private func sourceName(_ sample: HKSample) -> String { clean(sample.sourceRevision.source.name) }
    private func clean(_ name: String) -> String { name.replacingOccurrences(of: "\u{00A0}", with: " ") }

    // MARK: - Totals

    private func totals(_ start: Date, _ end: Date) async throws -> DayTotals {
        var totals = DayTotals()
        for entry in HealthTypes.cumulative {
            totals[keyPath: entry.field] = try await cumulativeSum(entry.type, entry.unit, start, end)
        }
        let window = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let stand = try await samples(HealthTypes.standHourType, window, as: HKCategorySample.self)
            .filter { $0.value == HKCategoryValueAppleStandHour.stood.rawValue }
        totals.standHours = stand.isEmpty ? nil : Double(stand.count)
        let mindful = try await samples(HealthTypes.mindfulType, window, as: HKCategorySample.self)
        totals.mindfulMin =
            mindful.isEmpty ? nil : mindful.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
        return totals
    }

    /// Uses a statistics collection so HealthKit de-duplicates overlapping sources and
    /// splits samples that straddle midnight, matching the Health app's daily totals.
    private func cumulativeSum(_ type: HKQuantityType, _ unit: HKUnit, _ start: Date, _ end: Date) async throws
        -> Double?
    {
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(
                type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .cumulativeSum,
            anchorDate: start,
            intervalComponents: DateComponents(day: 1))
        let collection = try await descriptor.result(for: store)
        return collection.statistics(for: start)?.sumQuantity()?.doubleValue(for: unit)
    }
}

extension HealthKitReader {
    /// Empty results can mean denied read access. Never treat the permission dialog as proof.
    func sampleDates(earliest: Bool) async throws -> [String: Date] {
        guard HKHealthStore.isHealthDataAvailable() else { throw SyncError.healthUnavailable }
        var dates: [String: Date] = [:]
        do {
            for (name, type) in HealthTypes.catalog {
                try Task.checkCancellation()
                let query = HKSampleQueryDescriptor(
                    predicates: [.sample(type: type, predicate: nil)],
                    sortDescriptors: [SortDescriptor(\.endDate, order: earliest ? .forward : .reverse)], limit: 1)
                dates[name] = try await query.result(for: store).first?.endDate
            }
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            throw SyncError.healthLocked
        }
        return dates
    }

    /// One bounded page per type. The caller checkpoints this page before asking for more.
    func changes(since anchors: [String: Data], from: Date, timeZone: TimeZone) async throws -> HealthChanges {
        var result = HealthChanges()
        let predicate = HKQuery.predicateForSamples(withStart: from, end: nil)
        let limit = 4096
        do {
            for (name, type) in HealthTypes.catalog {
                try Task.checkCancellation()
                var anchor: HKQueryAnchor?
                if let data = anchors[name] {
                    guard
                        let decoded = try? NSKeyedUnarchiver.unarchivedObject(
                            ofClass: HKQueryAnchor.self, from: data)
                    else { throw SyncError.badAnchor }
                    anchor = decoded
                }
                let query = HKAnchoredObjectQueryDescriptor(
                    predicates: [.sample(type: type, predicate: predicate)], anchor: anchor, limit: limit)
                let page = try await query.result(for: store)
                let count = page.addedSamples.count + page.deletedObjects.count
                result.more = result.more || count >= limit
                result.hadDeletions = result.hadDeletions || !page.deletedObjects.isEmpty
                result.newAnchors[name] = try NSKeyedArchiver.archivedData(
                    withRootObject: page.newAnchor, requiringSecureCoding: true)
                result.latestSampleAt[name] = page.addedSamples.map(\.endDate).max()
                let isSleep = name == "sleep"
                for sample in page.addedSamples {
                    let start = max(sample.startDate, from)
                    let end = sample.endDate
                    if !isSleep && end >= start && end.timeIntervalSince(start) < 86400
                        && Calendar.current.isDate(start, inSameDayAs: end) && timeZone == .current
                    {
                        result.dirtyDays.insert(LocalDay(date: end, timeZone: timeZone))
                    } else {
                        result.dirtyDays.formUnion(days(touchedBy: start, end: end, isSleep: isSleep, tz: timeZone))
                        if isSleep {
                            result.dirtyDays.insert(LocalDay(date: end, timeZone: timeZone).adding(days: 1))
                        }
                    }
                }
            }
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            throw SyncError.healthLocked
        }
        return result
    }
}
