import Foundation
import Testing
@testable import Skikaart

/// De app blijft 's nachts vaak in het geheugen. De volgende ochtend is het dan een nieuwe skidag.
@MainActor
@Suite("Nieuwe dag zonder herstart")
struct NewDayTests {
    private let yesterday = Date(timeIntervalSince1970: 1_770_714_000)
    private var today: Date { yesterday.addingTimeInterval(86_400) }

    private func sample(_ second: Double) -> TrackPoint {
        TrackPoint(t: (yesterday.timeIntervalSince1970 + second) * 1000, lon: 12.1, lat: 47.2 - second / 20000,
                   alt: 1600 - second, speed: nil, acc: 5)
    }

    private func opened(_ files: FileStore) async throws -> TrackRecorder {
        let date = TrackAnalyzer.todayDateString(yesterday)
        let day = DayFile(date: date, areaId: "test", locationName: nil, source: nil, points: (0...60).map { sample(Double($0)) })
        try await files.writeJSON(day, to: "days/\(date).json")
        try await files.writeJSON([date], to: "days-index.json")
        let recorder = TrackRecorder(files: files)
        recorder.clock = { [yesterday] in yesterday }
        await recorder.loadInitialState()
        #expect(recorder.livePoints.count == 61)
        recorder.clock = { [today] in today }
        return recorder
    }

    private func withFiles(_ body: (FileStore) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try await body(FileStore(rootURL: root))
    }

    @Test func startsEmptyAndKeepsYesterday() async throws {
        try await withFiles { files in
            let recorder = try await opened(files)
            await recorder.refreshDay()
            let old = TrackAnalyzer.todayDateString(yesterday), new = TrackAnalyzer.todayDateString(today)
            #expect(recorder.livePoints.isEmpty)
            #expect(recorder.liveStats.totalMeters == 0)
            #expect(recorder.selectedDate == new)
            #expect(recorder.recordedDays == [old])
            #expect(await recorder.loadDaySnapshot(new).points.isEmpty)
            #expect(await recorder.loadDaySnapshot(old).points.count == 61)
            #expect(await files.readJSON("days/\(old).json", as: DayFile.self)?.points.count == 61)
        }
    }

    /// Ook voordat de app zich ververst, staat gisteren nooit onder de datum van vandaag.
    @Test func neverLabelsYesterdayAsToday() async throws {
        try await withFiles { files in
            let recorder = try await opened(files)
            #expect(recorder.recordedDays == [TrackAnalyzer.todayDateString(yesterday)])
            #expect(await recorder.loadDaySnapshot(TrackAnalyzer.todayDateString(today)).points.isEmpty)
        }
    }

    @Test func forgottenRecordingEndsAndNewDayIsEmpty() async throws {
        try await withFiles { files in
            let recorder = try await opened(files)
            recorder.clock = { [yesterday] in yesterday }
            recorder.beginRecording(areaId: "test", now: yesterday)
            recorder.clock = { [today] in today }
            await recorder.refreshDay()
            #expect(!recorder.isRecording)
            #expect(recorder.livePoints.isEmpty)
            #expect(recorder.recordedDays == [TrackAnalyzer.todayDateString(yesterday)])
        }
    }

    @Test func keepsAnOlderDayInView() async throws {
        try await withFiles { files in
            let recorder = try await opened(files)
            try await files.writeJSON(DayFile(date: "2026-01-05", areaId: nil, locationName: nil, source: nil, points: [sample(0), sample(1)]),
                                      to: "days/2026-01-05.json")
            recorder.selectDay("2026-01-05")
            await recorder.refreshDay()
            #expect(recorder.livePoints.isEmpty)
            #expect(recorder.selectedDate == "2026-01-05")
            #expect(recorder.points.count == 2)
        }
    }

    /// Eerdere versies telden dezelfde afdalingen de volgende ochtend nog eens mee.
    @Test func removesRunsCountedAgainTheNextMorning() async throws {
        try await withFiles { files in
            let saved = ["ischgl": [
                "14": SkiedRunRecord(count: 3, lastDate: "2026-12-28", autoDetected: true,
                                     detectedSegmentIds: ["2026-12-27:run-0-90", "2026-12-27:run-200-280", "2026-12-28:run-0-90"]),
                "7": SkiedRunRecord(count: 3, lastDate: "2026-12-28", autoDetected: true,
                                    detectedSegmentIds: ["2026-12-27:run-300-380", "2026-12-28:run-10-95"]),
            ]]
            try await files.writeJSON(saved, to: "skied-runs.json")
            for _ in 0..<2 {
                let store = SkiedRunsStore(files: files)
                await store.load()
                let fixed = store.record(areaId: "ischgl", runKey: "14")
                #expect(fixed?.count == 2)
                #expect(fixed?.lastDate == "2026-12-27")
                #expect(fixed?.detectedSegmentIds == ["2026-12-27:run-0-90", "2026-12-27:run-200-280"])
                #expect(store.record(areaId: "ischgl", runKey: "7") == saved["ischgl"]?["7"])
            }
        }
    }
}
