import Foundation

/// Iedere GPS-levering wordt atomair bewaard. Alleen bij een vol blok of bij stoppen
/// wordt het bestaande dagbestand herschreven. Alle bestandshandelingen lopen op FileStore.
extension FileStore {
    static let trackBlockSize = 120

    private func checkedDay(_ path: String, date: String) throws -> DayFile? {
        guard exists(path) else { return nil }
        guard let day = readJSON(path, as: DayFile.self), day.date == date else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return day
    }

    @discardableResult
    func saveTrackBlock(date: String, areaId: String?, samples: [TrackPoint]) throws -> Bool {
        guard !samples.isEmpty else { return false }
        let path = "days/\(date).pending"
        var block = try checkedDay(path, date: date) ?? DayFile(date: date, areaId: areaId, points: [])
        if block.areaId == nil { block.areaId = areaId }
        for sample in samples where sample.t > (block.points.last?.t ?? -.infinity) {
            block.points.append(sample)
        }
        try writeJSON(block, to: path)
        guard block.points.count >= Self.trackBlockSize else { return false }
        try commitTrackBlock(date: date)
        return true
    }

    func commitTrackBlock(date: String) throws {
        let path = "days/\(date).pending"
        guard let block = try checkedDay(path, date: date) else { return }
        let destination = "days/\(date).json"
        var day = try checkedDay(destination, date: date) ?? DayFile(date: date, areaId: block.areaId, points: [])
        if day.areaId == nil { day.areaId = block.areaId }
        // Na onderbreking tussen de twee schrijfacties kan dit blok al zijn verwerkt.
        let last = day.points.last?.t ?? -.infinity
        day.points.append(contentsOf: block.points.filter { $0.t > last })
        try writeJSON(day, to: destination)
        try indexTrack(date)
        try FileManager.default.removeItem(at: url(for: path))
    }

    private func indexTrack(_ date: String) throws {
        let indexPath = "days-index.json"
        let saved = readJSON(indexPath, as: [String].self)
        if saved == nil && exists(indexPath) { throw CocoaError(.fileReadCorruptFile) }
        var index = saved ?? []
        if !index.contains(date) {
            index.append(date)
            try writeJSON(index.sorted(by: >), to: indexPath)
        }
    }

    /// Ook een onderbreking van gisteren moet bij de eerste start worden verwerkt.
    func recoverTrackBlocks() throws {
        let folder = url(for: "days")
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        var problem: Error?
        for name in names where name.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}\.pending$"#, options: .regularExpression) != nil {
            do {
                try commitTrackBlock(date: String(name.prefix(10)))
            } catch {
                problem = error
            }
        }
        if let problem { throw problem }
    }

    /// Alleen nodig als de opslag eerder tijdens deze sessie mislukte.
    func restoreTrackSnapshot(date: String, areaId: String?, samples: [TrackPoint]) throws {
        let path = "days/\(date).json"
        var day = try checkedDay(path, date: date) ?? DayFile(date: date, areaId: areaId, points: [])
        if day.areaId == nil { day.areaId = areaId }
        let existing = Set(day.points.map(\.t))
        day.points.append(contentsOf: samples.filter { !existing.contains($0.t) })
        day.points.sort { $0.t < $1.t }
        try writeJSON(day, to: path)
        try commitTrackBlock(date: date)
        try indexTrack(date)
    }

    func prepareRecording(date: String) throws {
        try commitTrackBlock(date: date)
        _ = try checkedDay("days/\(date).json", date: date)
    }
}

/// De opslag en de actuele GPS-status volgen alle metingen. Vermijd het opnieuw
/// analyseren van een volledige skidag bij elke update van Core Location.
struct TrackUpdateCadence {
    private var last: Date?
    mutating func shouldUpdate(at now: Date, foreground: Bool) -> Bool {
        let seconds = now.timeIntervalSince(last ?? .distantPast)
        guard seconds < 0 || seconds >= (foreground ? 5 : 20) else { return false }
        last = now
        return true
    }
}
