import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Skikaart

private final class InsightsBundleToken {}

struct SkiDayInsightsTests {
    /// Fictieve dag langs echte pistes in Ischgl: vier liften en vier afdalingen met een lange lunch.
    private func sampleStats() throws -> DayStats {
        let url = try #require(Bundle(for: InsightsBundleToken.self).url(forResource: "skidag-ischgl", withExtension: "json"))
        let start = 1_770_714_000_000.0
        let points = try JSONDecoder().decode([TrackPoint].self, from: Data(contentsOf: url)).map {
            TrackPoint(t: start + $0.t, lon: $0.lon, lat: $0.lat, alt: $0.alt, speed: $0.speed, acc: $0.acc)
        }
        return TrackAnalyzer.analyzeDay(points)
    }

    private func match(_ run: TrackSegment, _ label: String, _ hex: String, name: String = "Piste 24") -> TrackSegmentMatch {
        TrackSegmentMatch(segmentId: run.id, kind: "run", key: label, name: name, ref: "24", colorHex: hex, shape: "disc",
                          difficultyLabel: label, liftType: nil, typeLabel: nil, confidence: 1, midpoint: [10.3, 46.9], bounds: nil)
    }

    /// Dag met één afdaling per opgegeven lengte. Elke afdaling duurt tien minuten.
    private func day(_ date: String, runs: [Double], vertical: Double, top: Double = 2500) -> TrackDaySummary {
        TrackDaySummary(date: date, areaId: nil, stats: stats(runs: runs, vertical: vertical, top: top))
    }

    private func stats(runs: [Double], vertical: Double, top: Double = 2500, endT: Double? = nil) -> DayStats {
        let segments = runs.enumerated().map { i, meters in
            TrackSegment(kind: .run, from: i, to: i + 1, startT: Double(i) * 600_000, endT: Double(i + 1) * 600_000,
                         meters: meters, vertical: vertical / Double(runs.count), topSpeed: 10 + Double(i))
        }
        return DayStats(points: [], runs: segments, lifts: [], skiMeters: runs.reduce(0, +), totalMeters: runs.reduce(0, +),
                        vertical: vertical, topSpeed: 12, overallTopSpeed: 12, avgMovingSpeed: 8, currentSpeed: 0, maxAlt: top,
                        skiSeconds: Double(runs.count) * 600, movingSeconds: 0, totalSeconds: 0, startT: 0,
                        endT: endT ?? Double(runs.count) * 600_000)
    }

    @Test func timeAddsUpToTheWholeDay() throws {
        let stats = try sampleStats()
        #expect(stats.runs.count == 4)
        #expect(stats.lifts.count == 4)
        let split = try #require(SkiDayInsights.timeSplit(stats))
        let whole = (try #require(stats.endT) - (try #require(stats.startT))) / 1000
        #expect(abs(split.ski + split.lift + split.rest - whole) < 0.01)
        // De lunch van drie kwartier valt onder rust.
        #expect(split.rest > 2700)
        #expect(split.ski > 0 && split.lift > 0)
        #expect(SkiDayInsights.timeSplit(TrackAnalyzer.analyzeDay([])) == nil)
    }

    @Test func colorsAreGroupedAndUnknownComesLast() {
        let day = stats(runs: [100, 900, 300, 5000], vertical: 800)
        let matches = [day.runs[0].id: match(day.runs[0], "Rood", "#dc2626"), day.runs[1].id: match(day.runs[1], "Blauw", "#2563eb"),
                       day.runs[2].id: match(day.runs[2], "Rood", "#dc2626")]
        let shares = SkiDayInsights.colorShares(runs: day.runs, matches: matches)
        #expect(shares.map(\.label) == ["Blauw", "Rood", "Onbekend"])
        #expect(shares.map(\.meters) == [900, 400, 5000])
        #expect(shares.map(\.runs) == [1, 2, 1])
        #expect(shares.last?.colorHex == nil)
    }

    @Test func percentagesAlwaysReachOneHundred() {
        #expect(SkiDayInsights.percentages([1, 1, 1]).reduce(0, +) == 100)
        #expect(SkiDayInsights.percentages([60, 30, 10]) == [60, 30, 10])
        #expect(SkiDayInsights.percentages([0, 0]) == [0, 0])
        #expect(SkiDayInsights.percentages([]) == [])
    }

    @Test func bestRunsNeedMoreThanOneRun() {
        #expect(SkiDayInsights.bestRuns(stats(runs: [900], vertical: 200).runs).isEmpty)
        let runs = stats(runs: [900, 4000, 1200], vertical: 900).runs
        let best = SkiDayInsights.bestRuns(runs)
        #expect(best.map(\.kind) == [.longest, .mostVertical, .fastest])
        #expect(best[0].segment == runs[1])
        #expect(best[2].segment == runs[2])
        #expect(SkiDayInsights.averageSpeed(runs[0]) == 1.5)
    }

    @Test func elevationIsShortCompleteAndBreaksOnGaps() throws {
        let stats = try sampleStats()
        let samples = SkiDayInsights.elevation(points: stats.points, segments: stats.timelineSegments)
        #expect(samples.count > 50 && samples.count < 300)
        #expect(samples.map(\.id) == Array(0..<samples.count))
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0.t <= $1.t })
        #expect(samples.contains { $0.kind == .run } && samples.contains { $0.kind == .lift })
        // Binnen een aaneengesloten lijn zit nooit een gat van meer dan vijf minuten.
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0.piece != $1.piece || $1.t - $0.t <= 300_000 })
        #expect(zip(samples, samples.dropFirst()).contains { $0.piece != $1.piece && $1.t - $0.t > 300_000 })
        #expect(SkiDayInsights.elevation(points: [], segments: []).isEmpty)
        let flat = (0..<5).map { TrackPoint(t: Double($0) * 5000, lon: 10, lat: 47, alt: nil, speed: nil, acc: 5) }
        #expect(SkiDayInsights.elevation(points: flat, segments: []).isEmpty)
    }

    @Test func comparisonUsesOnlyOtherSkiDaysOfTheSeason() throws {
        var days = [day("2026-12-20", runs: [1000, 1000], vertical: 1000), day("2026-03-01", runs: [9000], vertical: 9000),
                    day("2026-12-22", runs: [500], vertical: 100)]
        let today = stats(runs: [3000, 3000, 3000], vertical: 3000)
        func compare() -> SeasonComparison? {
            SkiDayInsights.comparison(date: "2026-12-22", stats: today,
                                      summaries: Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) }))
        }
        #expect(compare() == nil)
        days.append(day("2026-12-21", runs: [2000], vertical: 2000))
        let result = try #require(compare())
        #expect(result.otherDays == 2)
        #expect(result.season == "2026/2027")
        #expect(result.rows.map(\.label) == ["Hoogtemeters", "Skiën", "Afdalingen", "Op de latten"])
        #expect(result.rows[0].average == "1.500 m")
        #expect(result.rows[0].change == 100)
        #expect(result.rows[2].average == "1,5")
    }

    @Test func recordsBelongToTheRightDay() {
        let walk = TrackDaySummary(date: "2026-12-01", areaId: nil, stats: DayStats(
            points: [], runs: [], lifts: [], skiMeters: 0, totalMeters: 9000, vertical: 0, topSpeed: 0, overallTopSpeed: 2,
            avgMovingSpeed: 1, currentSpeed: 0, maxAlt: 4000, skiSeconds: 0, movingSeconds: 0, totalSeconds: 0, startT: 0, endT: 1))
        let first = day("2026-12-20", runs: [3000, 500], vertical: 1500, top: 2800)
        #expect(SkiRecords.all([walk]).isEmpty)
        #expect(SkiRecords.held(on: first.date, days: [walk, first]).isEmpty)

        let second = day("2026-12-21", runs: [2000, 2000, 2000], vertical: 2000, top: 2810)
        let days = [second, walk, first]
        let all = SkiRecords.all(days)
        #expect(all.map(\.date) == ["2026-12-21", "2026-12-20", "2026-12-21"])
        #expect(all.map(\.value) == [2000, 3000, 2810])
        // Tien meter hoger is een record op het scherm, maar te weinig voor een melding.
        #expect(SkiRecords.held(on: second.date, days: days).map(\.kind) == [.bestDay, .highestPoint])
        #expect(SkiRecords.broken(on: second.date, days: days).map(\.kind) == [.bestDay])
        #expect(SkiRecords.broken(on: first.date, days: [walk, first]).isEmpty)
        // Gelijke stand: de oudste dag houdt het record.
        #expect(SkiRecords.all([day("2026-12-22", runs: [3000], vertical: 1), first]).first { $0.kind == .longestRun }?.date == first.date)
    }

    @Test func recordWaitsUntilTheRunIsOver() {
        #expect(SkiRecords.isSkiing(stats(runs: [900], vertical: 200, endT: 630_000)))
        #expect(!SkiRecords.isSkiing(stats(runs: [900], vertical: 200, endT: 660_000)))
        #expect(!SkiRecords.isSkiing(TrackAnalyzer.analyzeDay([])))
    }

    @MainActor @Test func recordIsAnnouncedOncePerDay() throws {
        let suite = "records-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let run = SkiRecord(kind: .longestRun, value: 3000, date: "2026-12-22")
        let point = SkiRecord(kind: .highestPoint, value: 2800, date: "2026-12-22")
        #expect(RecordNotifier(defaults: defaults).claim([run]) == [run])
        // Ook na een herstart van de app en bij een nog langere afdaling dezelfde dag.
        let next = RecordNotifier(defaults: defaults)
        #expect(next.claim([SkiRecord(kind: .longestRun, value: 4000, date: "2026-12-22")]).isEmpty)
        #expect(next.claim([run, point]) == [point])
        #expect(next.claim([SkiRecord(kind: .longestRun, value: 5000, date: "2026-12-23")]).count == 1)
    }

    @MainActor @Test func rendersStatistics() throws {
        let stats = try sampleStats()
        let samples = SkiDayInsights.elevation(points: stats.points, segments: stats.timelineSegments)
        let colors = [("Rood", "#dc2626"), ("Blauw", "#2563eb"), ("Zwart", "#15191e")]
        let matches = Dictionary(uniqueKeysWithValues: zip(stats.runs, colors).map { ($0.id, match($0, $1.0, $1.1)) })
        let others = [day("2026-12-20", runs: [1500, 1200], vertical: 900), day("2026-12-21", runs: [2600, 1800, 2000], vertical: 2100)]
        let comparison = SkiDayInsights.comparison(date: "2026-12-22", stats: stats,
                                                   summaries: Dictionary(uniqueKeysWithValues: others.map { ($0.date, $0) }))
        let start = try #require(stats.startT), end = try #require(stats.endT)
        let health = HealthDay(heart: stride(from: start, to: end, by: 60_000).map { t in
            let bpm = 118 + 34 * sin((t - start) / 540_000)
            return HeartSample(t: t, bpm: bpm, high: bpm + 4)
        }, kilocalories: 1243)
        let column = VStack(alignment: .leading, spacing: 14) {
            ForEach(SkiRecords.all([TrackDaySummary(date: "2026-12-22", areaId: nil, stats: stats)])) {
                SkiRecordRow(record: $0, detail: "Je beste tot nu toe")
            }
            SkiDayElevationChart(samples: samples)
            SkiDayHealthContent(day: health, segments: stats.timelineSegments, runs: stats.runs, matches: matches)
            SkiDayHealthEmpty()
            SkiDayTimeSection(split: SkiDayInsights.timeSplit(stats))
            SkiDayColorsSection(shares: SkiDayInsights.colorShares(runs: stats.runs, matches: matches))
            ForEach(SkiDayInsights.bestRuns(stats.runs)) { BestRunRow(run: $0, name: "Piste 24") }
            SkiDayComparisonSection(comparison: comparison, recording: true)
            SkiDayAreaSection(areaName: "Silvretta Arena Ischgl/Samnaun", skied: 23, total: 130)
            TrackTimelineRow(segment: stats.runs[3], runNumber: 4, match: matches[stats.runs[0].id])
        }
        .padding(16)
        .frame(width: 370)
        let sheet = HStack(alignment: .top, spacing: 0) {
            column.background(Color(white: 1)).environment(\.colorScheme, .light)
            column.background(Color(white: 0.11)).environment(\.colorScheme, .dark)
        }
        .environment(\.locale, .dutch)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size.width == 740)
        Attachment.record(try #require(image.pngData()), named: "skikaart-statistieken.png")
    }
}
