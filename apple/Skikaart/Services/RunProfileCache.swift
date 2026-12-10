import Foundation
import Observation

/// Profielstatistieken per piste voor het actieve gebied; gelijktijdige aanvragen delen één load.
@MainActor
@Observable
public final class RunProfileCache {
    public private(set) var areaId: String?
    private var results: [String: ProfileStats] = [:]
    @ObservationIgnored private var inFlight: [String: Task<ProfileStats?, Never>] = [:]

    public init() {}

    /// Wist resultaten en lopende loads (die niet worden geannuleerd; hun resultaat wordt genegeerd).
    public func reset(areaId: String?) {
        self.areaId = areaId
        results = [:]
        inFlight = [:]
    }

    public func cached(_ runKey: String) -> ProfileStats? {
        results[runKey]
    }

    public func profile(
        runKey: String,
        areaId: String,
        load: @escaping @MainActor () async -> ProfileStats?
    ) async -> ProfileStats? {
        if self.areaId != areaId { reset(areaId: areaId) }
        if let hit = results[runKey] { return hit }
        if let task = inFlight[runKey] { return await task.value }

        let task = Task { @MainActor [weak self] () -> ProfileStats? in
            let stats = await load()
            guard let self, self.areaId == areaId else { return stats }
            if let stats { self.results[runKey] = stats }
            self.inFlight[runKey] = nil
            return stats
        }
        inFlight[runKey] = task
        return await task.value
    }
}
