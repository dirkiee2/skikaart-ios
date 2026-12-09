import Foundation
import Testing
@testable import Skikaart

@MainActor
@Suite("RunProfileCache")
struct RunProfileCacheTests {
    private func makeStats() -> ProfileStats {
        let series = ProfileSeries(
            points: [[0, 0], [0, 1], [0, 2], [0, 3]],
            distances: [0, 100, 200, 300],
            heights: [2000, 1900, 1800, 1700],
            gradients: [0, 0, 0, 0],
            breaks: []
        )
        return ProfileStats(
            length: 300, top: 2000, bottom: 1700, vertical: 300,
            avgGradient: 10, maxGradient: 12, start: 2000, end: 1700,
            steepShare: 0, series: series
        )
    }

    /// Telt loads en houdt ze vast tot de test ze vrijgeeft.
    @MainActor
    private final class Gate {
        var calls = 0
        var continuation: CheckedContinuation<Void, Never>?
        var started: CheckedContinuation<Void, Never>?

        func waitUntilStarted() async {
            if calls > 0 { return }
            await withCheckedContinuation { started = $0 }
        }

        func load(_ stats: ProfileStats) async -> ProfileStats? {
            calls += 1
            started?.resume()
            started = nil
            await withCheckedContinuation { continuation = $0 }
            return stats
        }

        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    @Test func loadsOnce() async {
        let cache = RunProfileCache()
        let gate = Gate()
        let stats = makeStats()
        async let a = cache.profile(runKey: "26", areaId: "x") { await gate.load(stats) }
        async let b = cache.profile(runKey: "26", areaId: "x") { await gate.load(stats) }
        await gate.waitUntilStarted()
        gate.release()
        let (ra, rb) = await (a, b)
        #expect(gate.calls == 1)
        #expect(ra == stats)
        #expect(rb == stats)
        #expect(cache.cached("26") != nil)
    }

    @Test func resetDuringLoadDiscards() async {
        let cache = RunProfileCache()
        let gate = Gate()
        let stats = makeStats()
        async let a = cache.profile(runKey: "26", areaId: "x") { await gate.load(stats) }
        await gate.waitUntilStarted()
        cache.reset(areaId: "y")
        gate.release()
        _ = await a
        #expect(cache.cached("26") == nil)
        #expect(cache.areaId == "y")
    }
}
