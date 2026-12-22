import Foundation
import Testing
@testable import Skikaart

@Suite("Lange skidagen en herstel na onderbreking")
struct TrackStorageTests {
    private let date = "2026-02-10"

    private func sample(_ second: Int) -> TrackPoint {
        let uphill = Double(abs(300 - second % 600))
        return TrackPoint(t: 1_770_714_000_000 + Double(second) * 1000,
                          lon: 12.1, lat: 47.2 + uphill / 20000,
                          alt: 1600 + uphill, speed: nil, acc: 5)
    }

    @Test func eightHoursWithPhoneLocked() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let samples = (0...28800).map(sample)
        var background = TrackUpdateCadence()
        var foreground = TrackUpdateCadence()
        var locked = 0, visible = 0, commits = 0
        for point in samples {
            let time = Date(timeIntervalSince1970: point.t / 1000)
            if background.shouldUpdate(at: time, foreground: false) { locked += 1 }
            if foreground.shouldUpdate(at: time, foreground: true) { visible += 1 }
        }
        #expect(locked == 1441)
        #expect(visible == 5761)
        for start in stride(from: 0, to: samples.count, by: 30) {
            let batch = Array(samples[start...].prefix(30))
            if try await files.saveTrackBlock(date: date, areaId: "bbbfaa27816f", samples: batch) {
                commits += 1
            }
        }
        #expect(commits == 240)
        let reopened = FileStore(rootURL: root)
        try await reopened.recoverTrackBlocks()
        let saved = await reopened.readJSON("days/\(date).json", as: DayFile.self)
        let day = try #require(saved)
        #expect(day.points.count == 28801)
        let identical = day.points == samples
        #expect(identical)
        let stats = TrackAnalyzer.analyzeDay(day.points)
        #expect(stats.totalMeters > 100_000)
        #expect(stats.totalSeconds == 28800)
        let index = await reopened.readJSON("days-index.json", as: [String].self)
        #expect(index == [date])
        let pending = await reopened.exists("days/\(date).pending")
        #expect(!pending)
    }

    @Test func interruptedCommitDoesNotDuplicateOrLoseMetadata() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let first = DayFile(date: date, areaId: "original", locationName: "Gerlos", source: "GPX", points: [sample(0), sample(1)])
        try await files.writeJSON(first, to: "days/\(date).json")
        try await files.saveTrackBlock(date: date, areaId: "later", samples: [sample(1), sample(2)])
        try await files.recoverTrackBlocks()
        try await files.recoverTrackBlocks()
        var expected = first
        expected.points.append(sample(2))
        let actual = await files.readJSON("days/\(date).json", as: DayFile.self)
        #expect(actual == expected)
    }

    @Test func preservesUnreadableDayAndPendingSamples() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        try await files.writeString("defect", to: "days/\(date).json")
        try await files.saveTrackBlock(date: date, areaId: nil, samples: [sample(0)])
        do {
            try await files.recoverTrackBlocks()
            Issue.record("Een beschadigd dagbestand mag niet worden overschreven")
        } catch {
            let original = await files.readString("days/\(date).json")
            let pending = await files.readJSON("days/\(date).pending", as: DayFile.self)
            #expect(original == "defect")
            #expect(pending?.points == [sample(0)])
        }
    }

    @MainActor @Test func recoveryNeverStartsGPS() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = FileStore(rootURL: root)
        let today = TrackAnalyzer.todayDateString()
        let state = TrackingStateFile(areaId: "test", startedAt: Date().timeIntervalSince1970 * 1000)
        try await files.writeJSON(state, to: "tracking.json")
        try await files.saveTrackBlock(date: today, areaId: "test", samples: [sample(0)])
        let recorder = TrackRecorder(files: files)
        await recorder.loadInitialState()
        #expect(recorder.interruptedSession == state)
        #expect(!recorder.isRecording)
        #expect(recorder.points == [sample(0)])
    }
}
