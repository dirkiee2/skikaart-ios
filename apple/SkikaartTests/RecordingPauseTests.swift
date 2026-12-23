import Foundation
import Testing
@testable import Skikaart

@MainActor
struct RecordingPauseTests {
    private let start = Date(timeIntervalSinceNow: -60)

    private func point(_ seconds: Double, north meters: Double = 0, acc: Double = 5) -> TrackPoint {
        TrackPoint(t: start.addingTimeInterval(seconds).timeIntervalSince1970 * 1000,
                   lon: 10.3, lat: 46.96 + meters / 111_195, alt: 2000, speed: 5, acc: acc)
    }

    @Test func nothingIsRecordedDuringAPause() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recorder = TrackRecorder(files: FileStore(rootURL: root))
        var shared = 0, moved = 0
        recorder.onRecordedPoint = { _ in shared += 1 }
        recorder.onMovedWhilePaused = { moved += 1 }
        let now = Date()

        recorder.beginRecording(areaId: nil, now: start)
        recorder.receive([point(1), point(5, north: 20)], now: now)
        #expect(recorder.livePoints.count == 2)

        recorder.pause(at: start.addingTimeInterval(10))
        #expect(recorder.isRecording && recorder.isPaused)
        let sharedBefore = shared
        recorder.receive([point(15, north: 100), point(20, north: 600), point(25, north: 900)], now: now)
        #expect(recorder.livePoints.count == 2)
        #expect(shared == sharedBefore)
        #expect(moved == 1)

        recorder.resume(at: start.addingTimeInterval(40))
        #expect(!recorder.isPaused)
        // De teller slaat de dertig seconden pauze over, de opname houdt haar eigen begintijd.
        #expect(recorder.clockStart == start.addingTimeInterval(30))
        #expect(recorder.startedAt == start)
        // Een verlate meting uit de pauze telt niet alsnog mee.
        recorder.receive([point(30, north: 950), point(45, north: 1000)], now: now)
        #expect(recorder.livePoints.map(\.t) == [point(1).t, point(5).t, point(45).t])

        recorder.pause()
        recorder.stop()
        #expect(!recorder.isPaused && !recorder.isRecording && recorder.clockStart == nil)
    }

    @Test func pausesAddUpAndRepeatedTapsAreHarmless() {
        var pause = RecordingPause()
        pause.end(at: start)
        #expect(pause.total == 0)
        pause.begin(at: start, near: nil)
        pause.begin(at: start.addingTimeInterval(5), near: nil)
        pause.end(at: start.addingTimeInterval(20))
        pause.begin(at: start.addingTimeInterval(30), near: nil)
        pause.end(at: start.addingTimeInterval(40))
        #expect(pause.total == 30)
        #expect(pause.since == nil)
    }

    @Test func reminderNeedsAReliableMoveFromTheLunchSpot() {
        var pause = RecordingPause()
        // Het laatste punt is te oud: de eerste meting tijdens de pauze wordt de pauzeplek.
        pause.begin(at: start.addingTimeInterval(200), near: point(0))
        let samples = [point(210, north: 2000), point(220, north: 2090), point(230, north: 9000, acc: 1500),
                       point(100, north: 9000), point(240, north: 2130), point(250, north: 5000)]
        var alerts: [Bool] = []
        for sample in samples { alerts.append(pause.movedAway(sample)) }
        #expect(alerts == [false, false, false, false, true, false])
    }
}
