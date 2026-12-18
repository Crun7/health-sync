import HealthKit
import Testing

@testable import HealthSync

struct HealthTypesTests {
    @Test func everyMetricHasExactlyOneDiscreteEntry() {
        let metrics = HealthTypes.discrete.map(\.metric)
        #expect(Set(metrics) == Set(Metric.allCases))
        #expect(metrics.count == Metric.allCases.count)
    }

    @Test func unitsAreCompatibleWithTypes() {
        for entry in HealthTypes.discrete {
            #expect(entry.type.is(compatibleWith: entry.unit), "\(entry.metric)")
        }
        for entry in HealthTypes.cumulative {
            #expect(entry.type.is(compatibleWith: entry.unit), "\(entry.id.rawValue)")
            #expect(entry.type.aggregationStyle == .cumulative, "\(entry.id.rawValue)")
        }
    }

    @Test func allSleepStagesMap() {
        let mapped = (0...5).compactMap(HealthTypes.sleepStage)
        #expect(Set(mapped) == Set(SleepStage.allCases))
    }
}

struct HealthKitAuthorizationTests {
    /// HealthKit raises an exception for types that cannot be requested for reading;
    /// the status call validates the same set without showing UI.
    @Test func readTypesAreAcceptedByHealthKit() async throws {
        let status = try await HKHealthStore().statusForAuthorizationRequest(
            toShare: [], read: HealthTypes.readTypes)
        // A previous run may already have presented the prompt.
        #expect(status == .shouldRequest || status == .unnecessary)
    }
}
