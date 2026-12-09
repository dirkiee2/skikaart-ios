import Foundation
import QuartzCore
import Testing
@testable import Skikaart

@MainActor
@Suite("RunFillController")
struct RunFillControllerTests {
    /// Reeks A uit RunFillGeometryTests: een stuk, vier punten.
    private let seriesA = ProfileSeries(
        points: [[0, 0], [0, 1], [0, 2], [0, 3]],
        distances: [0, 100, 200, 300],
        heights: [2000, 1900, 1800, 1700],
        gradients: [0, 0, 0, 0],
        breaks: []
    )

    @MainActor
    private final class ManualDriver: RunFillFrameDriver {
        var tick: (@MainActor (CFTimeInterval) -> Void)?
        var stopCount = 0
        func start(_ tick: @escaping @MainActor (CFTimeInterval) -> Void) { self.tick = tick }
        func stop() { stopCount += 1; tick = nil }
        func fire(_ t: CFTimeInterval) { tick?(t) }
    }

    @MainActor
    private final class RecordingSink: RunFillSink {
        var received: [String] = []
        func showRunFill(geoJSON: String) { received.append(geoJSON) }
    }

    private func make() -> (RunFillController, ManualDriver, RecordingSink) {
        let driver = ManualDriver()
        let sink = RecordingSink()
        let controller = RunFillController(driver: driver)
        controller.sink = sink
        return (controller, driver, sink)
    }

    @Test func instantPlayShowsFullFill() {
        let (c, _, sink) = make()
        c.play(key: "a", series: seriesA, colorHex: "#2f6fd9", animated: false)
        #expect(sink.received.count == 1)
        #expect(!sink.received[0].contains("\"head\""))
        #expect(c.progress.isPlaying == false)
        #expect(c.progress.altitude == 1700)
        #expect(c.progress.key == "a")
    }

    @Test func animatedPlayAdvances() {
        let (c, driver, sink) = make()
        c.play(key: "a", series: seriesA, colorHex: "#2f6fd9", animated: true)
        driver.fire(0)
        driver.fire(0.75)
        #expect(sink.received.last?.contains("\"head\"") == true)
        #expect(c.progress.isPlaying == true)
        let stopsBefore = driver.stopCount
        driver.fire(1.5)
        #expect(sink.received.last?.contains("\"head\"") == false)
        #expect(c.progress.isPlaying == false)
        #expect(driver.stopCount == stopsBefore + 1)
        #expect(driver.tick == nil)
    }

    @Test func latestPlayWins() {
        let (c, driver, sink) = make()
        c.play(key: "a", series: seriesA, colorHex: "#2f6fd9", animated: true)
        driver.fire(0)
        let stopsBefore = driver.stopCount
        c.play(key: "b", series: seriesA, colorHex: "#d8363b", animated: true)
        #expect(driver.stopCount > stopsBefore)
        driver.fire(10)
        #expect(c.progress.isPlaying == true)
        driver.fire(11.5)
        let last = sink.received.last ?? ""
        #expect(last.contains("#d8363b"))
        #expect(!last.contains("#2f6fd9"))
        #expect(c.currentKey == "b")
    }

    @Test func clearEmpties() {
        let (c, _, sink) = make()
        c.play(key: "a", series: seriesA, colorHex: "#2f6fd9", animated: false)
        c.clear()
        #expect(sink.received.last == RunFillGeometry.emptyGeoJSON)
        #expect(c.currentKey == nil)
        #expect(c.progress.key == nil)
    }
}
