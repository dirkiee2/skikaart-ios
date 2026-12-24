import Foundation
import Testing
@testable import Skikaart

struct HealthInsightsTests {
    private let minute = 60_000.0

    private func sample(_ minutes: Double, _ bpm: Double, high: Double? = nil) -> HeartSample {
        HeartSample(t: minutes * minute, bpm: bpm, high: high ?? bpm)
    }

    private func segment(_ kind: TrackSegmentKind, _ from: Double, _ to: Double) -> TrackSegment {
        TrackSegment(kind: kind, from: Int(from), to: Int(to), startT: from * minute, endT: to * minute,
                     meters: 1000, vertical: 200, topSpeed: 12)
    }

    @Test func noMeasurementsMeansNoSummary() {
        #expect(HealthInsights.summary([], segments: []) == nil)
        #expect(HealthInsights.chart([]).isEmpty)
        #expect(HealthDay(heart: [], kilocalories: nil).isEmpty)
        #expect(!HealthDay(heart: [], kilocalories: 320).isEmpty)
    }

    /// Vijf minuten training met tien metingen mag niet zwaarder wegen dan een rustige meting later op de dag.
    @Test func denseMeasurementsDoNotDominateTheAverage() {
        let training = (0..<10).map { sample(Double($0) * 0.5, 160) }
        #expect(HealthInsights.average(training + [sample(30, 80)]) == 120)
    }

    @Test func splitsSkiingAndLifts() throws {
        let lift = segment(.lift, 0, 10), first = segment(.run, 10, 15), second = segment(.run, 20, 25)
        let samples = [sample(2, 90), sample(6, 94)]
            + [11, 12, 13].map { sample($0, 130) }
            + [21, 22, 23].map { sample($0, 150, high: 171) }
        let summary = try #require(HealthInsights.summary(samples, segments: [lift, first, second]))
        #expect(summary.lift == 92)
        #expect(summary.ski == 140)
        #expect(summary.highest == 171)
        #expect(summary.highestT == 21 * minute)
        #expect(summary.hardest?.segment == second)
        #expect(summary.hardest?.bpm == 150)
    }

    @Test func fewMeasurementsGiveNoHardestRun() throws {
        let runs = [segment(.run, 0, 5), segment(.run, 60, 65)]
        let summary = try #require(HealthInsights.summary([sample(2, 120), sample(62, 140)], segments: runs))
        #expect(summary.hardest == nil)
        #expect(summary.lift == nil)
        #expect(summary.ski == 130)
        #expect(summary.isSparse)
    }

    @Test func chartBreaksAfterALongGap() {
        let points = HealthInsights.chart([sample(0, 100), sample(5, 110), sample(10, 120), sample(45, 90)])
        #expect(points.map(\.piece) == [0, 0, 0, 1])
        #expect(points.map(\.isAlone) == [false, false, false, true])
        #expect(points.map(\.bpm) == [100, 110, 120, 90])
    }

    @Test func chartOfALongDayStaysSmall() {
        let samples = (0..<960).map { sample(Double($0) * 0.5, 120 + Double($0 % 10)) }
        let points = HealthInsights.chart(samples)
        #expect(HealthInsights.summary(samples, segments: [])?.isSparse == false)
        #expect(points.count <= 241 && points.count > 100)
        #expect(Set(points.map(\.id)).count == points.count)
        #expect(points.allSatisfy { $0.piece == 0 && $0.bpm >= 120 && $0.bpm <= 129 })
    }

    /// Zonder deze teksten sluit iOS de app zodra hij om toegang vraagt.
    @Test func explainsWhyHealthIsRead() {
        let bundle = Bundle(for: FamilyModel.self)
        for key in ["NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription"] {
            #expect((bundle.object(forInfoDictionaryKey: key) as? String)?.isEmpty == false)
        }
    }
}
