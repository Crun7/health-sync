import HealthKit

/// The catalog of HealthKit types the app reads, with the units used in JSON.
enum HealthTypes {
    struct Discrete {
        let metric: Metric
        let id: HKQuantityTypeIdentifier
        let unit: HKUnit
        let label: String
        /// Multiplier applied after conversion, e.g. 100 to turn HealthKit's 0–1 percent into 0–100.
        let scale: Double

        var type: HKQuantityType { HKQuantityType(id) }
    }

    struct Cumulative {
        let id: HKQuantityTypeIdentifier
        let unit: HKUnit
        let field: WritableKeyPath<DayTotals, Double?>

        var type: HKQuantityType { HKQuantityType(id) }
    }

    static var discrete: [Discrete] {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return [
            Discrete(metric: .heartRate, id: .heartRate, unit: bpm, label: "bpm", scale: 1),
            Discrete(metric: .restingHeartRate, id: .restingHeartRate, unit: bpm, label: "bpm", scale: 1),
            Discrete(
                metric: .heartRateVariabilitySDNN, id: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli),
                label: "ms", scale: 1),
            Discrete(
                metric: .walkingHeartRateAverage, id: .walkingHeartRateAverage, unit: bpm, label: "bpm", scale: 1),
            Discrete(
                metric: .heartRateRecoveryOneMinute, id: .heartRateRecoveryOneMinute, unit: bpm, label: "bpm",
                scale: 1),
            Discrete(
                metric: .vo2Max, id: .vo2Max,
                unit: HKUnit.literUnit(with: .milli).unitDivided(
                    by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute())),
                label: "mL/kg/min", scale: 1),
            Discrete(metric: .respiratoryRate, id: .respiratoryRate, unit: bpm, label: "breaths/min", scale: 1),
            Discrete(metric: .oxygenSaturation, id: .oxygenSaturation, unit: .percent(), label: "%", scale: 100),
            Discrete(
                metric: .appleSleepingWristTemperature, id: .appleSleepingWristTemperature, unit: .degreeCelsius(),
                label: "degC", scale: 1),
            Discrete(
                metric: .bodyTemperature, id: .bodyTemperature, unit: .degreeCelsius(), label: "degC", scale: 1),
            Discrete(
                metric: .sleepingBreathingDisturbances, id: .appleSleepingBreathingDisturbances, unit: .count(),
                label: "count", scale: 1),
            Discrete(metric: .bodyMass, id: .bodyMass, unit: .gramUnit(with: .kilo), label: "kg", scale: 1),
            Discrete(metric: .bodyFatPercentage, id: .bodyFatPercentage, unit: .percent(), label: "%", scale: 100),
            Discrete(metric: .leanBodyMass, id: .leanBodyMass, unit: .gramUnit(with: .kilo), label: "kg", scale: 1),
            Discrete(metric: .bodyMassIndex, id: .bodyMassIndex, unit: .count(), label: "kg/m2", scale: 1),
        ]
    }

    static var cumulative: [Cumulative] {
        [
            Cumulative(id: .stepCount, unit: .count(), field: \.steps),
            Cumulative(id: .activeEnergyBurned, unit: .kilocalorie(), field: \.activeKcal),
            Cumulative(id: .basalEnergyBurned, unit: .kilocalorie(), field: \.basalKcal),
            Cumulative(id: .appleExerciseTime, unit: .minute(), field: \.exerciseMin),
            Cumulative(id: .distanceWalkingRunning, unit: .meterUnit(with: .kilo), field: \.distanceKm),
            Cumulative(id: .flightsClimbed, unit: .count(), field: \.flights),
        ]
    }

    static var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }
    static var standHourType: HKCategoryType { HKCategoryType(.appleStandHour) }
    static var mindfulType: HKCategoryType { HKCategoryType(.mindfulSession) }
    static var stateOfMindType: HKSampleType { HKSampleType.stateOfMindType() }
    static var workoutType: HKWorkoutType { HKObjectType.workoutType() }

    /// Identifiers are also persisted as HealthKit cursor keys. Keep them stable across upgrades.
    static var catalog: [(String, HKSampleType)] {
        var entries: [(String, HKSampleType)] = discrete.map { ($0.metric.rawValue, $0.type) }
        entries += cumulative.map {
            ($0.id.rawValue.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: ""), $0.type)
        }
        entries += [
            ("sleep", sleepType), ("standHours", standHourType),
            ("mindful", mindfulType), ("stateOfMind", stateOfMindType),
            ("workouts", workoutType),
        ]
        return entries
    }

    static var readTypes: Set<HKObjectType> { Set(catalog.map { $0.1 as HKObjectType }) }

    static func sleepStage(_ value: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: .inBed
        case .asleepUnspecified: .asleepUnspecified
        case .awake: .awake
        case .asleepCore: .core
        case .asleepDeep: .deep
        case .asleepREM: .rem
        default: nil
        }
    }
}
