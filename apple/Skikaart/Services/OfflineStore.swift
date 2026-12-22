import CoreLocation
import Foundation
import MapLibre
import Observation
import UIKit

public enum OfflinePhase: String, Sendable, Equatable {
    case data
    case map
}

public enum OfflineDownloadMode: String, Sendable, Equatable {
    case full
    case missing
}

public struct OfflineProgressState: Sendable, Equatable {
    public let areaId: String
    public let mode: OfflineDownloadMode
    public let phase: OfflinePhase
    public let percent: Int
    public let bytes: Int64

    public var displayedPercent: Int { min(99, Int((overallFraction * 100).rounded())) }

    public var overallFraction: Double {
        if mode == .missing {
            return min(1.0, max(0.0, Double(percent) / 100.0))
        }
        if phase == .data {
            return min(0.15, max(0.0, Double(percent) * 0.0015))
        }
        return min(1.0, max(0.15, 0.15 + Double(percent) * 0.0085))
    }
}

private struct PackContextPayload: Codable {
    let packId: String
    let areaId: String
    let name: String
}

/// Beheert offline kaarten (`MLNOfflineStorage` zoom 10–15) plus pistes, plekken en hoogtetegels.
/// Bij verversen blijft een eerder compleet pakket intact tot de nieuwe 100% klaar is.
@MainActor
@Observable
public final class OfflineStore: NSObject {
    public static let minZoom: Double = 10
    public static let maxZoom: Double = 15
    private static let recordsPath = "offline-areas.json"

    public private(set) var records: [String: OfflineRecord] = [:]
    public private(set) var progress: OfflineProgressState?
    public var errorByArea: [String: String] = [:]

    private let files: FileStore
    private var isRemoving = false
    private(set) var checking: String?
    private(set) var verified: Set<String> = []
    private var activePackId: String?
    private var watchdog: Task<Void, Never>?
    private var lastProgress = ContinuousClock.now
    private var completedResources: UInt64 = 0
    private var activePackContinuation: CheckedContinuation<Int64, Error>?

    public init(files: FileStore = .shared) {
        self.files = files
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onPackProgressNotification(_:)),
            name: .MLNOfflinePackProgressChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onPackErrorNotification(_:)),
            name: .MLNOfflinePackError,
            object: nil
        )
    }

    public func loadRecords() async {
        guard progress == nil, checking == nil, !isRemoving else { return }
        isRemoving = true
        defer { isRemoving = false }
        guard let saved = await files.readJSON(Self.recordsPath, as: [String: OfflineRecord].self),
              !saved.isEmpty else { return }
        // MapLibre laadt de catalogus asynchroon. Een nil-catalogus zegt niets over de bestanden.
        let storage = MLNOfflineStorage.shared
        for _ in 0..<40 where storage.packs == nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let packs = storage.packs else {
            records = saved.filter { $0.value.complete }
            return
        }
        let available = Set(packs.compactMap { pack -> String? in
            guard pack.state != .invalid else { return nil }
            return (try? JSONDecoder().decode(PackContextPayload.self, from: pack.context))?.packId
        })
        var usable: [String: OfflineRecord] = [:]
        for (areaID, item) in saved {
            if let pending = item.pendingPackId, pending != item.packId {
                await removeNativePack(packId: pending)
            }
            if item.complete, available.contains(item.packId) {
                usable[areaID] = item.withPendingPack(nil)
                if item.pendingPackId != nil {
                    errorByArea[areaID] = "De update werd onderbroken. Je eerdere kaart is nog beschikbaar."
                }
            } else {
                if !item.complete, !item.packId.isEmpty { await removeNativePack(packId: item.packId) }
                errorByArea[areaID] = "De offline kaart ontbreekt of de download werd onderbroken. Download opnieuw op wifi."
            }
        }
        records = usable
        if saved != usable { try? await files.writeJSON(usable, to: Self.recordsPath) }
    }

    public func record(for areaId: String) -> OfflineRecord? {
        records[areaId]
    }

    /// Gebiedsgrenzen met extra marge rondom zodat omliggende dalen ook offline werken.
    public static func paddedBounds(for area: SkiArea) -> [Double] {
        guard area.b.count == 4 else { return area.b }
        let w = area.b[0], s = area.b[1], e = area.b[2], n = area.b[3]
        let px = max((e - w) * 0.15, 0.01)
        let py = max((n - s) * 0.15, 0.007)
        return [w - px, s - py, e + px, n + py]
    }

    // OpenFreeMap levert vectoren t/m z14. MapLibre vergroot deze bij z15.
    // Ruimte voor reliëf, lettertypes, plekken en lopende aanvragen.
    static func downloadZoom(for bounds: [Double]) -> Int {
        var tiles = 0
        for z in Int(minZoom)...14 {
            tiles += DEMStore.tileCount(for: bounds, zoom: z)
            if tiles > 520 { return z - 1 }
        }
        return Int(maxZoom)
    }

    public static func estimateMB(for area: SkiArea) -> Int {
        let bbox = paddedBounds(for: area)
        var kb = 0
        for z in Int(minZoom)...max(Int(minZoom), min(14, downloadZoom(for: bbox))) {
            kb += DEMStore.tileCount(for: bbox, zoom: z) * (z <= 13 ? 85 : 25)
        }
        return max(5, Int((Double(kb) / 1000).rounded()))
    }

    /// Bewaart kaart, pistes, plekken en hoogtetegels voor een skigebied.
    public func saveArea(
        _ area: SkiArea,
        core: SkiCore,
        areaStore: AreaStore,
        placeStore: PlaceStore,
        demStore: DEMStore
    ) async {
        guard progress == nil, checking == nil, !isRemoving else {
            errorByArea[area.id] = "Er loopt al een andere bewerking. Probeer het daarna opnieuw."
            return
        }
        verified.remove(area.id)
        errorByArea[area.id] = nil
        let existing = records[area.id]
        progress = OfflineProgressState(areaId: area.id, mode: .full, phase: .data, percent: 0, bytes: 0)
        defer { progress = nil }
        let newPackId = UUID().uuidString

        // Ruim eventueel achtergebleven pakket van een eerder afgebroken verversing op.
        if let pending = existing?.pendingPackId, pending != existing?.packId {
            await removeNativePack(packId: pending)
        }
        var validOld: OfflineRecord?
        if let existing, existing.complete, !existing.packId.isEmpty {
            validOld = existing.withPendingPack(nil)
        } else if let existing, !existing.packId.isEmpty {
            await removeNativePack(packId: existing.packId)
        }

        do {
            // 1. Pistes/liften, plekken en zoom-12 hoogtetegels
            let areaData = try await areaStore.loadAreaData(areaId: area.id)
            let places = await placeStore.loadPlacesResult(area: area, core: core, offlineAreaJSON: areaData.dataJSON)
            let placesOk = places.saved

            let padded = Self.paddedBounds(for: area)
            let areaId = area.id
            let (demTotal, demFailed) = await demStore.preloadTiles(for: padded, maxConcurrent: 6, requireDisk: true) { done, total in
                let pct = Int((Double(done) / Double(max(1, total)) * 100.0).rounded())
                Task { @MainActor [weak self] in
                    guard let self, self.progress?.areaId == areaId, self.progress?.phase == .data else { return }
                    self.progress = OfflineProgressState(areaId: areaId, mode: .full, phase: .data, percent: pct, bytes: 0)
                }
            }

            // 2. MapLibre offline kaartpakket (nieuw pakket naast het oude)
            // Bewaar ook het eerste pakket vóór het downloaden. Onvoltooide pakketten
            // blijven buiten de zichtbare lijst en worden na een herstart opgeruimd.
            var journal = records
            journal[area.id] = validOld?.withPendingPack(newPackId) ?? OfflineRecord(
                areaId: area.id, name: area.n, packId: newPackId, savedAt: 0, bytes: 0,
                complete: false, placesOk: placesOk, demTotal: demTotal, demFailed: demFailed, pendingPackId: nil
            )
            try await files.writeJSON(journal, to: Self.recordsPath)
            let style = try await core.nativeBaseStyleJSON()
            progress = OfflineProgressState(areaId: area.id, mode: .full, phase: .map, percent: 0, bytes: 0)
            let bytes = try await downloadMapPack(area: area, bounds: padded, packId: newPackId, style: style)

            let completed = OfflineRecord(
                areaId: area.id,
                name: area.n,
                packId: newPackId,
                savedAt: Date().timeIntervalSince1970 * 1000.0,
                bytes: bytes,
                complete: true,
                placesOk: placesOk,
                demTotal: demTotal,
                demFailed: demFailed,
                pendingPackId: nil
            )
            try await persistRecord(completed)

            // Oude kaartpakket pas verwijderen nadat het nieuwe 100% bewaard is.
            if let oldId = validOld?.packId, oldId != newPackId {
                await removeNativePack(packId: oldId)
            }

            UINotificationFeedbackGenerator().notificationOccurred(completed.isFull ? .success : .warning)
        } catch {
            // De voltooiingscallback wist activePackId ook als het schrijven van de index nog kan mislukken.
            await removeNativePack(packId: newPackId)
            activePackId = nil
            if let validOld {
                try? await persistRecord(validOld)
                errorByArea[area.id] = "Bijwerken is niet gelukt (\(error.localizedDescription)). Je eerder bewaarde versie blijft gewoon werken."
            } else {
                try? await files.writeJSON(records, to: Self.recordsPath)
                errorByArea[area.id] = "Bewaren is niet helemaal gelukt (\(error.localizedDescription)). Probeer het opnieuw met een goede verbinding."
            }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    /// Haalt alleen ontbrekende plekken of hoogtetegels opnieuw op zonder het kaartpakket opnieuw te downloaden.
    public func retryMissing(
        _ area: SkiArea,
        core: SkiCore,
        areaStore: AreaStore,
        placeStore: PlaceStore,
        demStore: DEMStore
    ) async {
        guard progress == nil, checking == nil, !isRemoving else {
            errorByArea[area.id] = "Er loopt al een andere bewerking. Probeer het daarna opnieuw."
            return
        }
        guard let existing = records[area.id], existing.complete, !existing.packId.isEmpty else {
            await saveArea(area, core: core, areaStore: areaStore, placeStore: placeStore, demStore: demStore)
            return
        }

        verified.remove(area.id)
        errorByArea[area.id] = nil
        progress = OfflineProgressState(areaId: area.id, mode: .missing, phase: .data, percent: 0, bytes: 0)

        do {
            let areaData = try await areaStore.loadAreaData(areaId: area.id, preferCache: true)
            let places = await placeStore.loadPlacesResult(area: area, core: core, offlineAreaJSON: areaData.dataJSON)
            let placesOk = places.saved

            var demTotal = existing.demTotal ?? 0
            var demFailed = existing.demFailed ?? 0
            if demFailed > 0 || existing.demTotal == nil {
                let padded = Self.paddedBounds(for: area)
                let areaId = area.id
                let res = await demStore.preloadTiles(for: padded, maxConcurrent: 6, requireDisk: true) { done, total in
                    let pct = Int((Double(done) / Double(max(1, total)) * 100.0).rounded())
                    Task { @MainActor [weak self] in
                        guard let self, self.progress?.areaId == areaId, self.progress?.phase == .data else { return }
                        self.progress = OfflineProgressState(areaId: areaId, mode: .missing, phase: .data, percent: pct, bytes: 0)
                    }
                }
                demTotal = res.total
                demFailed = res.failed
            }

            let updated = OfflineRecord(
                areaId: existing.areaId,
                name: existing.name,
                packId: existing.packId,
                savedAt: Date().timeIntervalSince1970 * 1000.0,
                bytes: existing.bytes,
                complete: true,
                placesOk: placesOk,
                demTotal: demTotal,
                demFailed: demFailed,
                pendingPackId: nil
            )
            try await persistRecord(updated)
            progress = nil
            UINotificationFeedbackGenerator().notificationOccurred(updated.isFull ? .success : .warning)
        } catch {
            progress = nil
            errorByArea[area.id] = "Aanvullen is niet gelukt (\(error.localizedDescription))."
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    // Alleen lokale opslag lezen. Geen kaarttegels verversen of ontbrekende bestanden ophalen.
    func checkSaved(_ area: SkiArea) async {
        let id = area.id
        guard progress == nil, checking == nil, !isRemoving, let rec = records[id] else { return }
        checking = id
        defer { checking = nil }
        verified.remove(id)
        guard let packs = MLNOfflineStorage.shared.packs else {
            errorByArea[id] = "De kaartlijst wordt geladen. Controleer straks opnieuw."
            return
        }
        guard packs.contains(where: { pack in
            guard pack.state != .invalid else { return false }
            return (try? JSONDecoder().decode(PackContextPayload.self, from: pack.context))?.packId == rec.packId
        }) else {
            errorByArea[id] = "Het kaartpakket ontbreekt. Download de kaart opnieuw."
            records.removeValue(forKey: id)
            try? await files.writeJSON(records, to: Self.recordsPath)
            return
        }
        let slopes = try? await AreaStore(files: files).loadAreaData(areaId: id, localOnly: true)
        let places = await PlaceStore(files: files).hasVerifiedPlaces(id)
        let tiles = await DEMStore(files: files).checkDisk(for: Self.paddedBounds(for: area))
        let result = OfflineRecord(areaId: id, name: rec.name, packId: rec.packId, savedAt: rec.savedAt,
            bytes: rec.bytes, complete: true, placesOk: places, demTotal: tiles.total, demFailed: tiles.failed,
            pendingPackId: nil, slopesMissing: slopes == nil)
        do {
            try await persistRecord(result)
            verified.insert(id)
            errorByArea[id] = nil
        } catch {
            records[id] = result
            errorByArea[id] = "Controle uitgevoerd, maar het resultaat kon niet worden bewaard."
        }
    }

    public func removeArea(_ areaId: String) async {
        guard progress == nil, checking == nil, !isRemoving else {
            errorByArea[areaId] = "Wacht tot de lopende bewerking klaar is."
            return
        }
        isRemoving = true
        defer { isRemoving = false }
        var next = records
        next.removeValue(forKey: areaId)
        do {
            try await files.writeJSON(next, to: Self.recordsPath)
        } catch {
            errorByArea[areaId] = "Kan de offline lijst niet bijwerken. De kaart is behouden."
            return
        }
        if let rec = records[areaId] {
            if !rec.packId.isEmpty {
                await removeNativePack(packId: rec.packId)
            }
            if let pending = rec.pendingPackId, pending != rec.packId {
                await removeNativePack(packId: pending)
            }
        }
        records = next
        verified.remove(areaId)
        errorByArea.removeValue(forKey: areaId)
    }

    // MARK: - MapLibre MLNOfflineStorage

    func downloadMapPack(area: SkiArea, bounds: [Double], packId: String, style: String,
                         stallTimeout: Duration = .seconds(90)) async throws -> Int64 {
        let zoom = Self.downloadZoom(for: bounds)
        guard zoom >= Int(Self.minZoom) else {
            throw NSError(domain: "OfflineStore", code: -4,
                          userInfo: [NSLocalizedDescriptionKey: "Kies een kleiner gebied voor de offlinekaart."])
        }
        try await files.writeString(style, to: "style-offline-base.json")
        let styleURL = await files.url(for: "style-offline-base.json")

        let coordBounds = MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: bounds[1], longitude: bounds[0]),
            ne: CLLocationCoordinate2D(latitude: bounds[3], longitude: bounds[2])
        )
        let region = MLNTilePyramidOfflineRegion(
            styleURL: styleURL,
            bounds: coordBounds,
            fromZoomLevel: Self.minZoom,
            toZoomLevel: Double(zoom)
        )
        let contextData = try JSONEncoder().encode(PackContextPayload(packId: packId, areaId: area.id, name: area.n))

        activePackId = packId
        completedResources = 0
        lastProgress = .now
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                guard let deadline = self?.lastProgress.advanced(by: stallTimeout) else { return }
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard let self, self.activePackId == packId else { return }
                if self.lastProgress.advanced(by: stallTimeout) <= .now {
                    self.finishActivePack(with: .failure(NSError(
                        domain: "OfflineStore", code: -3,
                        userInfo: [NSLocalizedDescriptionKey: "Geen voortgang. Controleer je verbinding en probeer opnieuw."]
                    )))
                    return
                }
            }
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.activePackContinuation = continuation
            MLNOfflineStorage.shared.addPack(for: region, withContext: contextData) { [weak self] pack, error in
                let errMsg = error?.localizedDescription
                let hasPack = pack != nil
                pack?.resume()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.activePackId == packId else {
                        if hasPack, !self.records.values.contains(where: { $0.packId == packId }) {
                            await self.removeNativePack(packId: packId)
                        }
                        return
                    }
                    if !hasPack {
                        self.finishActivePack(with: .failure(NSError(
                            domain: "OfflineStore",
                            code: -1,
                            userInfo: [NSLocalizedDescriptionKey: errMsg ?? "Kon offline kaartpakket niet aanmaken."]
                        )))
                    }
                }
            }
        }
    }

    private func removeNativePack(packId: String) async {
        guard let packs = MLNOfflineStorage.shared.packs else { return }
        for pack in packs {
            if let ctx = try? JSONDecoder().decode(PackContextPayload.self, from: pack.context),
               ctx.packId == packId {
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    MLNOfflineStorage.shared.removePack(pack) { _ in
                        cont.resume()
                    }
                }
            }
        }
    }

    private func persistRecord(_ rec: OfflineRecord) async throws {
        var next = records
        next[rec.areaId] = rec
        try await files.writeJSON(next, to: Self.recordsPath)
        records = next
    }

    private func finishActivePack(with result: Result<Int64, Error>) {
        guard let cont = activePackContinuation else { return }
        watchdog?.cancel()
        watchdog = nil
        activePackContinuation = nil
        activePackId = nil
        cont.resume(with: result)
    }

    @objc nonisolated private func onPackProgressNotification(_ note: Notification) {
        guard let pack = note.object as? MLNOfflinePack,
              pack.state != .invalid,
              let ctx = try? JSONDecoder().decode(PackContextPayload.self, from: pack.context) else {
            return
        }
        let packId = ctx.packId
        let areaId = ctx.areaId
        let state = pack.state
        let prog = pack.progress
        let completed = prog.countOfResourcesCompleted
        let expected = prog.countOfResourcesExpected
        let bytes = Int64(prog.countOfBytesCompleted)
        let pct: Int = expected > 0 ? min(100, Int((Double(completed) / Double(expected) * 100.0).rounded())) : 0

        Task { @MainActor [weak self] in
            guard let self, self.activePackId == packId else { return }
            if bytes >= 36_000_000 || completed >= 2_500 {
                self.finishActivePack(with: .failure(NSError(
                    domain: "OfflineStore", code: -5,
                    userInfo: [NSLocalizedDescriptionKey: "Deze kaart is te groot voor offlinegebruik. Kies een kleiner gebied."]
                )))
                return
            }
            if UInt64(completed) > self.completedResources || bytes > (self.progress?.bytes ?? 0) {
                self.completedResources = UInt64(completed)
                self.lastProgress = .now
            }
            self.progress = OfflineProgressState(areaId: areaId, mode: .full, phase: .map, percent: pct, bytes: bytes)
            if state == .complete || (expected > 0 && completed >= expected && prog.maximumResourcesExpected == expected) {
                self.finishActivePack(with: .success(bytes))
            }
        }
    }

    @objc nonisolated private func onPackErrorNotification(_ note: Notification) {
        guard let pack = note.object as? MLNOfflinePack,
              pack.state != .invalid,
              let ctx = try? JSONDecoder().decode(PackContextPayload.self, from: pack.context) else {
            return
        }
        let packId = ctx.packId
        let message = (note.userInfo?.values.first(where: { $0 is Error }) as? Error)?.localizedDescription
            ?? "Download onderbroken"

        Task { @MainActor [weak self] in
            guard let self, self.activePackId == packId else { return }
            self.finishActivePack(with: .failure(NSError(
                domain: "OfflineStore",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: message]
            )))
        }
    }
}


private extension OfflineRecord {
    func withPendingPack(_ pending: String?) -> OfflineRecord {
        OfflineRecord(areaId: areaId, name: name, packId: packId, savedAt: savedAt, bytes: bytes,
                      complete: complete, placesOk: placesOk, demTotal: demTotal, demFailed: demFailed,
                      pendingPackId: pending, slopesMissing: slopesMissing)
    }
}
