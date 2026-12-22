import Compression
import Foundation
import UniformTypeIdentifiers

extension UTType {
    public static let fitActivity = UTType(importedAs: "com.garmin.fit", conformingTo: .data)
    /// Slopes-exportbestand (`.slopes`, ZIP-archief met `Metadata.xml` en `GPS.csv`).
    public static let slopesArchive = UTType(importedAs: "com.getslopes.slopes", conformingTo: .zip)
    /// Standaard GPX-spoorbestand (`.gpx`, XML).
    public static let gpxTrack = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

/// Eén geparste skidag uit een extern bestand (`.fit`, `.slopes` of `.gpx`).
public struct ImportedSkiDay: Sendable, Equatable {
    public let date: String
    public let locationName: String?
    public let source: String
    public let points: [TrackPoint]

    public init(date: String, locationName: String?, source: String, points: [TrackPoint]) {
        self.date = date
        self.locationName = locationName
        self.source = source
        self.points = points
    }
}

/// Samenvatting na het importeren van één of meer bestanden in de geschiedenis.
public struct TrackImportSummary: Sendable, Equatable {
    public let importedDates: [String]
    public let addedDays: Int
    public let mergedDays: Int
    public let duplicateDays: Int
    public let failedFiles: [String]

    public var totalSuccessDays: Int {
        addedDays + mergedDays
    }

    public var headlineMessage: String {
        if addedDays > 0 && mergedDays == 0 {
            if addedDays == 1, let only = importedDates.first {
                return "Skidag van \(SkiDayDateFormatter.longDate(only).lowercased()) geïmporteerd."
            }
            return "\(addedDays) skidagen geïmporteerd in je geschiedenis."
        }
        if addedDays > 0 && mergedDays > 0 {
            return "\(addedDays) nieuwe en \(mergedDays) aangevulde skidagen geïmporteerd."
        }
        if mergedDays > 0 {
            if mergedDays == 1, let only = importedDates.first {
                return "Skidag van \(SkiDayDateFormatter.longDate(only).lowercased()) aangevuld met nieuwe GPS-punten."
            }
            return "\(mergedDays) skidagen aangevuld met nieuwe GPS-punten."
        }
        if duplicateDays > 0 {
            return duplicateDays == 1
                ? "Deze skidag stond al in je geschiedenis."
                : "Deze \(duplicateDays) skidagen stonden al in je geschiedenis."
        }
        return "Geen bruikbare skidagen gevonden in de gekozen bestanden."
    }
}

public enum TrackImportError: LocalizedError, Sendable, Equatable {
    case unreadableFile(String)
    case corruptArchive
    case missingGpsData
    case unsupportedFormat(String)
    case tooFewPoints

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            return "Kon \"\(name)\" niet openen."
        case .corruptArchive:
            return "Het Slopes- of ZIP-bestand is beschadigd of niet ondersteund."
        case .missingGpsData:
            return "Dit bestand bevat geen GPS-spoor (`GPS.csv`)."
        case .unsupportedFormat(let name):
            return "\"\(name)\" is geen geldige FIT-, Slopes- of GPX-opname."
        case .tooFewPoints:
            return "Het bestand bevat te weinig geldige GPS-punten om een skidag te maken."
        }
    }
}

// MARK: - Hoofdparser voor .fit, .slopes, .zip-bundels en .gpx

/// Uitgelezen ruwe bestandsdata voor verwerking buiten de hoofdthread (Swift 6 `Sendable`).
public struct LoadedTrackFile: Sendable {
    public let fileName: String
    public let result: Result<Data, any Error>

    public init(fileName: String, result: Result<Data, any Error>) {
        self.fileName = fileName
        self.result = result
    }
}

public enum TrackImportParser {
    /// Bestandstypen die de iOS Bestanden-kiezer toestaat bij het importeren.
    public static var supportedContentTypes: [UTType] {
        Array(Set([.slopesArchive, .gpxTrack, .zip, .xml, .fitActivity,
                   UTType(filenameExtension: "fit") ?? .fitActivity]))
    }

    /// Leest geselecteerde URL's (met security-scoped toegang waar nodig) direct uit naar geheugen.
    public static func readFiles(from urls: [URL]) -> [LoadedTrackFile] {
        urls.map { url in
            let name = url.lastPathComponent
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                return LoadedTrackFile(fileName: name, result: .success(data))
            } catch {
                return LoadedTrackFile(fileName: name, result: .failure(TrackImportError.unreadableFile(name)))
            }
        }
    }

    /// Parseert ruwe bestandsdata van een `.fit`-, `.slopes`-, `.zip`- (met meerdere `.slopes`/`.gpx`-bestanden) of `.gpx`-bestand.
    public static func parse(data: Data, fileName: String) throws -> [ImportedSkiDay] {
        try parse(data: data, fileName: fileName, depth: 0)
    }

    private static func parse(data: Data, fileName: String, depth: Int) throws -> [ImportedSkiDay] {
        guard depth <= 2 else { throw TrackImportError.corruptArchive }
        let lowerExt = (fileName as NSString).pathExtension.lowercased()
        if lowerExt == "fit" { return try FITTrack.parse(data) }
        if isZipArchive(data) || lowerExt == "slopes" || lowerExt == "zip" {
            return try parseZipContainer(data: data, fileName: fileName, depth: depth)
        }
        if lowerExt == "gpx" || lowerExt == "xml" || looksLikeXML(data) {
            return try parseGPX(data: data, fallbackName: stripExtension(fileName))
        }
        throw TrackImportError.unsupportedFormat(fileName)
    }

    private static func parseZipContainer(data: Data, fileName: String, depth: Int) throws -> [ImportedSkiDay] {
        let reader = try MiniZipReader(data: data)

        // Controleer eerst of dit een map/bundel-ZIP is met meerdere losse spoorbestanden erin.
        let nestedArchives = reader.entries.filter { entry in
            let lower = entry.name.lowercased()
            if lower.hasPrefix("__macosx/") || entry.lastPathComponent.hasPrefix("._") || lower.hasSuffix("/") {
                return false
            }
            return lower.hasSuffix(".fit") || lower.hasSuffix(".slopes") || lower.hasSuffix(".gpx")
        }
        if !nestedArchives.isEmpty {
            var collected: [ImportedSkiDay] = []
            var remainingBytes = 64 * 1024 * 1024
            var firstFailure: Error?
            for entry in nestedArchives {
                guard entry.uncompressedSize <= remainingBytes else { throw TrackImportError.corruptArchive }
                remainingBytes -= entry.uncompressedSize
                do {
                    let nestedData = try reader.extract(entry)
                    guard nestedData.count == entry.uncompressedSize else { throw TrackImportError.corruptArchive }
                    let days = try parse(data: nestedData, fileName: entry.lastPathComponent, depth: depth + 1)
                    collected.append(contentsOf: days)
                } catch { if firstFailure == nil { firstFailure = error } }
            }
            if !collected.isEmpty { return collected }
            if let firstFailure { throw firstFailure }
        }

        // Anders: enkel Slopes-archief met Metadata.xml en GPS.csv (of RawGPS.csv).
        return [try parseSlopesArchive(reader: reader, fileName: fileName)]
    }

    private static func parseSlopesArchive(reader: MiniZipReader, fileName: String) throws -> ImportedSkiDay {
        let gpsEntry = reader.entry(named: "gps.csv") ?? reader.entry(named: "rawgps.csv")
        guard let gpsEntry else {
            throw TrackImportError.missingGpsData
        }

        let gpsData = try reader.extract(gpsEntry)
        let points = parseSlopesCSV(gpsData)
        guard points.count >= 2 else {
            throw TrackImportError.tooFewPoints
        }

        var metadata = SlopesMetadata()
        if let metaEntry = reader.entry(named: "metadata.xml"),
           let metaData = try? reader.extract(metaEntry) {
            metadata = SlopesMetadataParser.parse(metaData)
        }

        let date: String
        if let metaDate = metadata.localDate {
            date = metaDate
        } else if let firstT = points.first?.t {
            date = TrackAnalyzer.todayDateString(Date(timeIntervalSince1970: firstT / 1000.0))
        } else {
            date = TrackAnalyzer.todayDateString()
        }

        return ImportedSkiDay(
            date: date,
            locationName: metadata.locationName,
            source: "slopes",
            points: points
        )
    }

    /// Parseert `GPS.csv` / `RawGPS.csv` uit Slopes:
    /// `timestamp(s),lat,lon,alt(m),course(deg),speed(m/s),horizontalAccuracy(m),verticalAccuracy(m)`.
    public static func parseSlopesCSV(_ data: Data) -> [TrackPoint] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return []
        }
        var out: [TrackPoint] = []
        out.reserveCapacity(1024)

        text.enumerateLines { line, _ in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let cols = trimmed.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3,
                  let rawTime = Double(cols[0].trimmingCharacters(in: .whitespaces)),
                  let lat = Double(cols[1].trimmingCharacters(in: .whitespaces)),
                  let lon = Double(cols[2].trimmingCharacters(in: .whitespaces)),
                  rawTime.isFinite, rawTime > 0,
                  lat.isFinite, (-90.0...90.0).contains(lat),
                  lon.isFinite, (-180.0...180.0).contains(lon) else {
                return
            }

            let tMs = rawTime < 1_000_000_000_000.0 ? rawTime * 1000.0 : rawTime
            let alt: Double? = cols.count > 3 ? finiteDouble(cols[3]) : nil
            let speed: Double? = cols.count > 5 ? finiteNonNegativeDouble(cols[5]) : nil
            let acc: Double? = cols.count > 6 ? finiteNonNegativeDouble(cols[6]) : nil

            out.append(TrackPoint(t: tMs, lon: lon, lat: lat, alt: alt, speed: speed, acc: acc))
        }

        if out.count > 1 {
            out.sort { $0.t < $1.t }
        }
        return out
    }

    /// Parseert een GPX-bestand (`.gpx`) en splitst eventueel over meerdere kalenderdagen.
    public static func parseGPX(data: Data, fallbackName: String? = nil) throws -> [ImportedSkiDay] {
        let parsed = GPXTrackParser.parse(data)
        guard parsed.points.count >= 2 else {
            throw TrackImportError.tooFewPoints
        }

        // Groepeer op lokale datum (uit het ISO8601-tijdstempel) zodat meerdaagse GPX-exports netjes per dag binnenkomen.
        var byDate: [String: [TrackPoint]] = [:]
        for item in parsed.points {
            byDate[item.localDate, default: []].append(item.point)
        }

        let location = parsed.name ?? cleanFallbackName(fallbackName)
        let days = byDate.compactMap { date, pts -> ImportedSkiDay? in
            let sorted = pts.sorted { $0.t < $1.t }
            guard sorted.count >= 2 else { return nil }
            return ImportedSkiDay(date: date, locationName: location, source: "gpx", points: sorted)
        }
        .sorted { $0.date < $1.date }

        guard !days.isEmpty else {
            throw TrackImportError.tooFewPoints
        }
        return days
    }

    private static func isZipArchive(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return data[data.startIndex] == 0x50
            && data[data.startIndex + 1] == 0x4B
            && data[data.startIndex + 2] == 0x03
            && data[data.startIndex + 3] == 0x04
    }

    private static func looksLikeXML(_ data: Data) -> Bool {
        guard let prefix = String(data: data.prefix(256), encoding: .utf8) else { return false }
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<gpx")
    }

    private static func finiteDouble(_ raw: Substring) -> Double? {
        guard let v = Double(raw.trimmingCharacters(in: .whitespaces)), v.isFinite else { return nil }
        return v
    }

    private static func finiteNonNegativeDouble(_ raw: Substring) -> Double? {
        guard let v = finiteDouble(raw), v >= 0 else { return nil }
        return v
    }

    private static func stripExtension(_ fileName: String) -> String {
        (fileName as NSString).deletingPathExtension
    }

    private static func cleanFallbackName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Slopes Metadata.xml-parser

private struct SlopesMetadata {
    var localDate: String?
    var locationName: String?
}

private final class SlopesMetadataParser: NSObject, XMLParserDelegate {
    private var metadata = SlopesMetadata()

    static func parse(_ data: Data) -> SlopesMetadata {
        let parser = XMLParser(data: data)
        let delegate = SlopesMetadataParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.metadata
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        guard elementName == "Activity" else { return }
        if let start = attributeDict["start"] ?? attributeDict["recordStart"] {
            metadata.localDate = extractISODatePrefix(start)
        }
        if let loc = attributeDict["locationName"] {
            let formatted = formatLocationName(loc)
            if !formatted.isEmpty {
                metadata.locationName = formatted
            }
        }
    }

    private func extractISODatePrefix(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return nil }
        let prefix = String(trimmed.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, Int(parts[0]) != nil,
              parts[1].count == 2, Int(parts[1]) != nil,
              parts[2].count == 2, Int(parts[2]) != nil else {
            return nil
        }
        return prefix
    }

    private func formatLocationName(_ raw: String) -> String {
        let segments = raw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return segments.joined(separator: ", ")
    }
}

// MARK: - GPX-parser

private struct GPXParsedResult {
    var name: String?
    var points: [(localDate: String, point: TrackPoint)] = []
}

private final class GPXTrackParser: NSObject, XMLParserDelegate {
    private var result = GPXParsedResult()
    private var elementStack: [String] = []
    private var currentText = ""

    private var currentLat: Double?
    private var currentLon: Double?
    private var currentAlt: Double?
    private var currentSpeed: Double?
    private var currentTimeMs: Double?
    private var currentDateStr: String?
    private var syntheticBaseMs: Double = Date().timeIntervalSince1970 * 1000.0
    private var syntheticCount = 0

    static func parse(_ data: Data) -> GPXParsedResult {
        let parser = XMLParser(data: data)
        let delegate = GPXTrackParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.result
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        let local = localName(elementName)
        elementStack.append(local)
        currentText = ""

        if local == "trkpt" || local == "rtept" {
            currentLat = attributeDict["lat"].flatMap(Double.init)
            currentLon = attributeDict["lon"].flatMap(Double.init)
            currentAlt = nil
            currentSpeed = nil
            currentTimeMs = nil
            currentDateStr = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = localName(elementName)
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = elementStack.count >= 2 ? elementStack[elementStack.count - 2] : nil

        if local == "name", (parent == "trk" || parent == "metadata"), result.name == nil, !text.isEmpty {
            result.name = text
        } else if local == "ele", let v = Double(text), v.isFinite {
            currentAlt = v
        } else if local == "speed", let v = Double(text), v.isFinite, v >= 0 {
            currentSpeed = v
        } else if local == "time", !text.isEmpty {
            if let parsed = parseISO8601(text) {
                currentTimeMs = parsed.timeIntervalSince1970 * 1000.0
                // Behoud de lokale datum uit het tijdstempel als er een tijdzone-offset (bijv. +01:00) in staat.
                if hasExplicitTimezoneOffset(text), let prefix = extractDatePrefix(text) {
                    currentDateStr = prefix
                } else {
                    currentDateStr = TrackAnalyzer.todayDateString(parsed)
                }
            }
        } else if local == "trkpt" || local == "rtept" {
            if let lat = currentLat, let lon = currentLon,
               lat.isFinite, (-90.0...90.0).contains(lat),
               lon.isFinite, (-180.0...180.0).contains(lon) {
                let tMs: Double
                let dateStr: String
                if let explicitMs = currentTimeMs {
                    tMs = explicitMs
                    dateStr = currentDateStr ?? TrackAnalyzer.todayDateString(Date(timeIntervalSince1970: explicitMs / 1000.0))
                } else {
                    tMs = syntheticBaseMs + Double(syntheticCount) * 3000.0
                    syntheticCount += 1
                    dateStr = TrackAnalyzer.todayDateString(Date(timeIntervalSince1970: tMs / 1000.0))
                }
                let pt = TrackPoint(
                    t: tMs,
                    lon: lon,
                    lat: lat,
                    alt: currentAlt,
                    speed: currentSpeed,
                    acc: nil
                )
                result.points.append((dateStr, pt))
            }
            currentLat = nil
            currentLon = nil
        }

        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
        currentText = ""
    }

    private func localName(_ raw: String) -> String {
        if let colon = raw.lastIndex(of: ":") {
            return String(raw[raw.index(after: colon)...]).lowercased()
        }
        return raw.lowercased()
    }

    private func parseISO8601(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) {
            return d
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    private func hasExplicitTimezoneOffset(_ raw: String) -> Bool {
        guard let tIdx = raw.firstIndex(of: "T") ?? raw.firstIndex(of: "t") else { return false }
        let timePart = raw[tIdx...]
        return timePart.contains("+") || timePart.contains("-")
    }

    private func extractDatePrefix(_ raw: String) -> String? {
        guard raw.count >= 10 else { return nil }
        let prefix = String(raw.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else {
            return nil
        }
        return prefix
    }
}

// MARK: - Nul-afhankelijkheid ZIP-lezer (Apple Compression-framework)

/// Leest standaard ZIP-archieven (Stored & Raw Deflate, inclusief Data Descriptors zoals in `.slopes`).
public struct MiniZipReader: Sendable {
    public struct Entry: Sendable, Equatable {
        public let name: String
        public let compressionMethod: UInt16
        public let compressedSize: Int
        public let uncompressedSize: Int
        public let localHeaderOffset: Int

        public var lastPathComponent: String {
            (name as NSString).lastPathComponent
        }
    }

    public let entries: [Entry]
    private let data: Data

    /// Veiligheidslimiet per uitgepakt bestand (64 MB).
    private static let maxUncompressedBytes = 64 * 1024 * 1024

    public init(data: Data) throws {
        guard data.count >= 22 else {
            throw TrackImportError.corruptArchive
        }
        self.data = data

        // 1. Zoek End of Central Directory-record (PK\x05\x06) vanaf het einde van het bestand.
        let minOffset = max(0, data.count - 65_557)
        var eocdOffset: Int?
        var cursor = data.count - 22
        while cursor >= minOffset {
            if Self.readUInt32LE(data, at: cursor) == 0x0605_4b50 {
                let commentLen = Int(Self.readUInt16LE(data, at: cursor + 20))
                if cursor + 22 + commentLen == data.count {
                    eocdOffset = cursor
                    break
                }
            }
            cursor -= 1
        }
        guard let eocd = eocdOffset else {
            throw TrackImportError.corruptArchive
        }

        let totalEntries = Int(Self.readUInt16LE(data, at: eocd + 10))
        let cdSize = Int(Self.readUInt32LE(data, at: eocd + 12))
        let cdOffset = Int(Self.readUInt32LE(data, at: eocd + 16))
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= data.count else {
            throw TrackImportError.corruptArchive
        }

        // 2. Lees de Central Directory (hier staan altijd de exacte groottes, ook bij flag_bits & 0x08).
        var parsed: [Entry] = []
        parsed.reserveCapacity(totalEntries)
        var offset = cdOffset
        let cdEnd = cdOffset + cdSize

        for _ in 0..<totalEntries {
            guard offset + 46 <= cdEnd,
                  Self.readUInt32LE(data, at: offset) == 0x0201_4b50 else {
                throw TrackImportError.corruptArchive
            }
            let method = Self.readUInt16LE(data, at: offset + 10)
            let compSize = Int(Self.readUInt32LE(data, at: offset + 20))
            let uncompSize = Int(Self.readUInt32LE(data, at: offset + 24))
            let nameLen = Int(Self.readUInt16LE(data, at: offset + 28))
            let extraLen = Int(Self.readUInt16LE(data, at: offset + 30))
            let commentLen = Int(Self.readUInt16LE(data, at: offset + 32))
            let localOffset = Int(Self.readUInt32LE(data, at: offset + 42))

            let nameStart = offset + 46
            let nextOffset = nameStart + nameLen + extraLen + commentLen
            guard nextOffset <= cdEnd else {
                throw TrackImportError.corruptArchive
            }

            let nameData = data.subdata(in: nameStart..<(nameStart + nameLen))
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            parsed.append(Entry(
                name: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            ))
            offset = nextOffset
        }

        self.entries = parsed
    }

    /// Zoekt een bestand op bestandsnaam (hoofdletterongevoelig, negeert `__MACOSX`).
    public func entry(named lowercasedFileName: String) -> Entry? {
        entries.first { entry in
            let lowerPath = entry.name.lowercased()
            if lowerPath.hasPrefix("__macosx/") || entry.lastPathComponent.hasPrefix("._") {
                return false
            }
            return entry.lastPathComponent.lowercased() == lowercasedFileName
        }
    }

    public func extract(_ entry: Entry) throws -> Data {
        let lfh = entry.localHeaderOffset
        guard lfh >= 0, lfh + 30 <= data.count,
              Self.readUInt32LE(data, at: lfh) == 0x0403_4b50 else {
            throw TrackImportError.corruptArchive
        }
        let localNameLen = Int(Self.readUInt16LE(data, at: lfh + 26))
        let localExtraLen = Int(Self.readUInt16LE(data, at: lfh + 28))
        let dataStart = lfh + 30 + localNameLen + localExtraLen
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= 0, dataEnd <= data.count else {
            throw TrackImportError.corruptArchive
        }

        if entry.compressedSize == 0 && entry.uncompressedSize == 0 {
            return Data()
        }

        let compressed = data.subdata(in: dataStart..<dataEnd)
        switch entry.compressionMethod {
        case 0:
            return compressed
        case 8:
            guard entry.uncompressedSize <= Self.maxUncompressedBytes else {
                throw TrackImportError.corruptArchive
            }
            return try Self.inflateRawDeflate(compressed, expectedSize: entry.uncompressedSize)
        default:
            throw TrackImportError.corruptArchive
        }
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        // Apple's `COMPRESSION_ZLIB` verwerkt RFC 1951 raw deflate-streams direct zonder zlib-header.
        // We voegen +64 bytes marge toe zodat een geslaagde decode altijd strikt kleiner blijft dan `capacity`.
        var capacity = max(expectedSize > 0 ? (expectedSize + 64) : (compressed.count * 4), 4096)
        capacity = min(capacity, maxUncompressedBytes)

        for _ in 0..<8 {
            var output = Data(count: capacity)
            let decodedSize: Int = compressed.withUnsafeBytes { srcRaw in
                guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return output.withUnsafeMutableBytes { dstRaw in
                    guard let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstPtr,
                        capacity,
                        srcPtr,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedSize > 0 && decodedSize < capacity {
                output.count = decodedSize
                return output
            }
            if decodedSize == expectedSize && expectedSize > 0 {
                output.count = decodedSize
                return output
            }
            if capacity >= maxUncompressedBytes {
                break
            }
            capacity = min(capacity * 2, maxUncompressedBytes)
        }
        throw TrackImportError.corruptArchive
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }
}
