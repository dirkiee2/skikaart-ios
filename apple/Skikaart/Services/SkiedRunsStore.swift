import Foundation
import Observation

/// Eén afgevinkte piste per skigebied (handmatig of automatisch herkend uit Mijn skidag).
public struct SkiedRunRecord: Codable, Sendable, Equatable {
    public var count: Int
    public var lastDate: String
    public var autoDetected: Bool
    public var detectedSegmentIds: [String]

    public init(count: Int = 1, lastDate: String, autoDetected: Bool = false, detectedSegmentIds: [String] = []) {
        self.count = count
        self.lastDate = lastDate
        self.autoDetected = autoDetected
        self.detectedSegmentIds = detectedSegmentIds
    }
}

/// Filter voor de pistelijst op het tabblad Pistes ("Gebied uitspelen").
public enum SkiedRunFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Alle"
    case skied = "Geskied"
    case todo = "Nog te doen"

    public var id: String { rawValue }
}

/// Houdt per skigebied bij welke pistes geskied zijn (`Documents/skikaart/skied-runs.json`).
@MainActor
@Observable
public final class SkiedRunsStore {
    private static let fileName = "skied-runs.json"
    private static let repairedName = "skied-runs-repaired"

    public private(set) var byArea: [String: [String: SkiedRunRecord]] = [:]

    private let files: FileStore

    public init(files: FileStore = .shared) {
        self.files = files
    }

    public func load() async {
        if let saved: [String: [String: SkiedRunRecord]] = await files.readJSON(Self.fileName, as: [String: [String: SkiedRunRecord]].self) {
            byArea = saved
        }
        // Eenmalig, zodat latere tellingen nooit worden aangepast.
        guard await !files.exists(Self.repairedName) else { return }
        byArea = byArea.mapValues { $0.mapValues(Self.withoutRepeatedMorning) }
        guard (try? await files.writeJSON(byArea, to: Self.fileName)) != nil else { return }
        try? await files.writeString("1", to: Self.repairedName)
    }

    /// Eerdere versies telden de afdalingen van gisteren opnieuw mee als de app 's nachts openstond.
    /// Exact hetzelfde segment op dezelfde piste op een latere dag is zo'n dubbele telling.
    private nonisolated static func withoutRepeatedMorning(_ record: SkiedRunRecord) -> SkiedRunRecord {
        var seen: Set<Substring> = [], kept: [String] = []
        for token in record.detectedSegmentIds.sorted() where seen.insert(token.drop { $0 != ":" }).inserted {
            kept.append(token)
        }
        let removed = record.detectedSegmentIds.count - kept.count
        guard removed > 0, let last = kept.compactMap({ $0.split(separator: ":").first }).max() else { return record }
        var result = record
        result.detectedSegmentIds = kept
        result.count = max(1, record.count - removed)
        if !record.detectedSegmentIds.filter({ !kept.contains($0) && $0.hasPrefix(record.lastDate) }).isEmpty {
            result.lastDate = String(last)
        }
        return result
    }

    public func isSkied(areaId: String, runKey: String) -> Bool {
        byArea[areaId]?[runKey] != nil
    }

    public func record(areaId: String, runKey: String) -> SkiedRunRecord? {
        byArea[areaId]?[runKey]
    }

    public func skiedKeys(in areaId: String) -> [String] {
        guard let map = byArea[areaId] else { return [] }
        return Array(map.keys).sorted()
    }

    public func skiedCount(in areaId: String) -> Int {
        byArea[areaId]?.count ?? 0
    }

    /// Handmatig afvinken of ongedaan maken vanuit het piste-detailscherm of via vegen in de lijst.
    public func toggleManual(areaId: String, runKey: String, date: String = TrackAnalyzer.todayDateString()) {
        var areaMap = byArea[areaId] ?? [:]
        if areaMap[runKey] != nil {
            areaMap.removeValue(forKey: runKey)
        } else {
            areaMap[runKey] = SkiedRunRecord(count: 1, lastDate: date, autoDetected: false, detectedSegmentIds: [])
        }
        if areaMap.isEmpty {
            byArea.removeValue(forKey: areaId)
        } else {
            byArea[areaId] = areaMap
        }
        persist()
    }

    /// Markeert een piste als geskied vanuit automatische GPS-herkenning; voorkomt dubbeltellen per segment.
    @discardableResult
    public func markAutoDetected(areaId: String, runKey: String, segmentId: String, date: String) -> Bool {
        let token = "\(date):\(segmentId)"
        var areaMap = byArea[areaId] ?? [:]
        if var existing = areaMap[runKey] {
            if existing.detectedSegmentIds.contains(token) {
                return false
            }
            existing.count += 1
            if date > existing.lastDate {
                existing.lastDate = date
            }
            existing.autoDetected = true
            existing.detectedSegmentIds.append(token)
            areaMap[runKey] = existing
        } else {
            areaMap[runKey] = SkiedRunRecord(count: 1, lastDate: date, autoDetected: true, detectedSegmentIds: [token])
        }
        byArea[areaId] = areaMap
        persist()
        return true
    }

    private func persist() {
        let snapshot = byArea
        Task { [files] in
            try? await files.writeJSON(snapshot, to: Self.fileName)
        }
    }
}
