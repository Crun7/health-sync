import Foundation
import Testing

@testable import HealthSync

struct DayBuilderTests {
    let builder = DayBuilder(now: Fx.t("2026-10-10 09:00"))

    @Test func overnightSleepLandsOnWakeDay() throws {
        let night = [
            Fx.sleep("2026-10-08 23:40", "2026-10-09 07:10", .inBed),
            Fx.sleep("2026-10-08 23:50", "2026-10-09 01:00", .core),
            Fx.sleep("2026-10-09 01:00", "2026-10-09 02:00", .deep),
            Fx.sleep("2026-10-09 02:00", "2026-10-09 02:15", .awake),
            Fx.sleep("2026-10-09 02:15", "2026-10-09 07:10", .rem),
        ]
        let (wakeDay, _) = builder.build(Fx.input("2026-10-09", sleep: night))
        let s = try #require(wakeDay.sleep?[Fx.watch])
        #expect(s.bedtime == "2026-10-08T23:40:00+08:00")
        #expect(s.wake == "2026-10-09T07:10:00+08:00")
        #expect(s.coreMin == 70 && s.deepMin == 60 && s.awakeMin == 15 && s.remMin == 295)
        #expect(s.asleepMin == 425)
        #expect(s.inBedMin == 450)

        let (bedDay, _) = builder.build(Fx.input("2026-10-08", sleep: night))
        #expect(bedDay.sleep == nil)
    }

    @Test func twoDevicesStaySeparate() throws {
        let night = [
            Fx.sleep("2026-10-08 23:00", "2026-10-09 07:00", .core, Fx.watch),
            Fx.sleep("2026-10-08 23:30", "2026-10-09 06:30", .core, Fx.oura),
        ]
        let (d, raw) = builder.build(Fx.input("2026-10-09", sleep: night))
        #expect(d.sleep?[Fx.watch]?.asleepMin == 480)
        #expect(d.sleep?[Fx.oura]?.asleepMin == 420)
        #expect(raw.sleepStages.count == 2)
    }

    @Test func afternoonNapIsSeparate() throws {
        let samples = [
            Fx.sleep("2026-10-08 23:00", "2026-10-09 07:00", .core),
            Fx.sleep("2026-10-09 14:00", "2026-10-09 14:30", .core),
        ]
        let s = try #require(builder.build(Fx.input("2026-10-09", sleep: samples)).0.sleep?[Fx.watch])
        #expect(s.asleepMin == 480)
        #expect(
            s.naps == [
                DailySummary.Nap(
                    start: "2026-10-09T14:00:00+08:00", end: "2026-10-09T14:30:00+08:00", asleepMin: 30)
            ])
    }

    @Test func longWakeSplitsSessionsAndLongerIsMain() throws {
        let samples = [
            Fx.sleep("2026-10-08 23:00", "2026-10-09 01:00", .core),
            // 70 minutes with no samples
            Fx.sleep("2026-10-09 02:10", "2026-10-09 07:10", .core),
        ]
        let s = try #require(builder.build(Fx.input("2026-10-09", sleep: samples)).0.sleep?[Fx.watch])
        #expect(s.bedtime == "2026-10-09T02:10:00+08:00")
        #expect(s.asleepMin == 300)
        #expect(s.naps?.count == 1)
    }

    @Test func emptyDayOmitsSectionsAndEncodes() throws {
        let (d, raw) = builder.build(Fx.input("2026-10-09"))
        #expect(d.sleep == nil && d.heart == nil && d.activity == nil && d.workouts == nil)
        #expect(d.recovery == nil && d.mind == nil && d.body == nil)
        let json = String(data: try JSONCoding.encoder().encode(d), encoding: .utf8)!
        #expect(!json.contains("null"))
        #expect(!json.contains("\"heart\""))
        _ = try JSONCoding.encoder().encode(raw)
    }

    @Test func workoutHeartRateUsesOnlyWorkoutWindow() throws {
        let workout = WorkoutSample(
            type: "traditionalStrengthTraining", start: Fx.t("2026-10-09 18:30"),
            end: Fx.t("2026-10-09 19:25"), kcal: 310.4, distanceKm: nil, source: Fx.watch)
        let hr = [
            Fx.q(.heartRate, "2026-10-09 12:00", 70),
            Fx.q(.heartRate, "2026-10-09 18:40", 120),
            Fx.q(.heartRate, "2026-10-09 19:00", 160),
            Fx.q(.heartRate, "2026-10-09 21:00", 65),
        ]
        let (d, raw) = builder.build(Fx.input("2026-10-09", quantities: hr, workouts: [workout]))
        let w = try #require(d.workouts?.first)
        #expect(w.avgBpm == 140 && w.maxBpm == 160 && w.durationMin == 55 && w.kcal == 310)
        #expect(w.hrSeries == nil)
        #expect(raw.workouts.first?.hrSeries?.count == 2)
        #expect(d.heart?.hrBpm?[Fx.watch] == DailySummary.Stats(avg: 103.8, min: 65, max: 160, n: 4))
    }

    @Test func bodyUsesLastMeasurement() {
        let w = [Fx.q(.bodyMass, "2026-10-09 07:00", 70.6), Fx.q(.bodyMass, "2026-10-09 21:00", 70.2)]
        #expect(builder.build(Fx.input("2026-10-09", quantities: w)).0.body?.weightKg == 70.2)
    }

    @Test func completeOnlyForPastDays() {
        #expect(builder.build(Fx.input("2026-10-10")).0.complete == false)
        #expect(builder.build(Fx.input("2026-10-09")).0.complete == true)
    }

    @Test func overnightWristTempLandsOnWakeDay() {
        let temp = Fx.q(.appleSleepingWristTemperature, "2026-10-08 23:30", 36.1, end: "2026-10-09 07:00")
        #expect(builder.build(Fx.input("2026-10-09", quantities: [temp])).0.recovery?.wristTempC?[Fx.watch] == 36.1)
        #expect(builder.build(Fx.input("2026-10-08", quantities: [temp])).0.recovery == nil)
    }
}
