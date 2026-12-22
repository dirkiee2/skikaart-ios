import Foundation

/// Leest uitsluitend GPS-records uit FIT-activiteiten. Andere velden (waaronder
/// hartslag, serienummer en developer data) slaan we over zonder ze te bewaren.
/// Formaat en schalen volgens https://developer.garmin.com/fit/protocol/
enum FITTrack {
    enum Failure: LocalizedError {
        case malformed, notActivity, tooLarge, noTrack
        var errorDescription: String? {
            switch self {
            case .malformed: "Dit FIT-bestand is onvolledig of beschadigd. Exporteer het origineel opnieuw."
            case .notActivity: "Kies een opgenomen Garmin-activiteit. Een geplande route bevat geen skidag."
            case .tooLarge: "Dit bestand is te groot. Exporteer één activiteit tegelijk."
            case .noTrack: "Deze activiteit heeft te weinig GPS-punten met tijd. Kies een buitenopname met GPS."
            }
        }
    }

    private struct Field {
        let number: Int
        let size: Int
        let type: Int
    }

    private struct Definition {
        let bigEndian: Bool
        let message: Int
        let fields: [Field]
        let extraBytes: Int
    }

    private struct Reader {
        let bytes: [UInt8]
        var offset: Int
        let limit: Int

        mutating func take(_ size: Int, big: Bool = false) throws -> Int {
            guard (1...4).contains(size), offset + size <= limit else { throw Failure.malformed }
            var value = 0
            for index in 0..<size {
                let shift = big ? size - 1 - index : index
                value |= Int(bytes[offset + index]) << (8 * shift)
            }
            offset += size
            return value
        }

        mutating func skip(_ size: Int) throws {
            guard size <= limit - offset else { throw Failure.malformed }
            offset += size
        }

        mutating func definition(developer: Bool) throws -> Definition {
            try skip(1)
            let architecture = try take(1)
            guard architecture <= 1 else { throw Failure.malformed }
            let message = try take(2, big: architecture == 1)
            let count = try take(1)
            var fields: [Field] = []
            for _ in 0..<count {
                let field = try Field(number: take(1), size: take(1), type: take(1) & 31)
                guard field.size > 0 else { throw Failure.malformed }
                fields.append(field)
            }
            var extra = 0
            if developer {
                let extensions = try take(1)
                for _ in 0..<extensions {
                    try skip(1)
                    extra += try take(1)
                    try skip(1)
                }
            }
            return Definition(bigEndian: architecture == 1, message: message, fields: fields, extraBytes: extra)
        }
    }

    private static let table: [UInt16] = (0..<256).map { index in
        var crc = UInt16(index)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xA001 : 0) }
        return crc
    }

    private static func validCRC(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.reduce(UInt16(0)) { crc, value in
            (crc >> 8) ^ table[Int(UInt8(truncatingIfNeeded: crc) ^ value)]
        } == 0
    }

    static func parse(_ data: Data) throws -> [ImportedSkiDay] {
        guard data.count <= 32 * 1024 * 1024 else { throw Failure.tooLarge }
        let bytes = [UInt8](data)
        guard bytes.count >= 14, [12, 14].contains(Int(bytes[0])),
              bytes[8..<12].elementsEqual(".FIT".utf8) else { throw Failure.malformed }
        let headerSize = Int(bytes[0])
        var header = Reader(bytes: bytes, offset: 4, limit: headerSize)
        let size = try header.take(4)
        guard headerSize + size + 2 == bytes.count else { throw Failure.malformed }
        if headerSize == 14, bytes[12] != 0 || bytes[13] != 0 {
            guard validCRC(bytes[..<14]) else { throw Failure.malformed }
        }
        guard validCRC(bytes[...]) else { throw Failure.malformed }
        var input = Reader(bytes: bytes, offset: headerSize, limit: headerSize + size)
        var definitions: [Int: Definition] = [:]
        var lastStamp: Int?
        var fileType: Int?
        var points: [TrackPoint] = []
        var utcOffset: Int?
        let semicircle = 180.0 / 2_147_483_648
        let epoch = 631_065_600 // 31 december 1989, UTC

        while input.offset < input.limit {
            let code = try input.take(1)
            let compressed = code & 0x80 != 0
            let local = compressed ? (code >> 5) & 3 : code & 15
            if !compressed && code & 0x40 != 0 {
                definitions[local] = try input.definition(developer: code & 0x20 != 0)
                continue
            }
            guard let format = definitions[local] else { throw Failure.malformed }
            var stamp: Int?
            if compressed {
                guard let lastStamp else { throw Failure.malformed }
                stamp = lastStamp + (((code & 31) - (lastStamp & 31)) & 31)
            }
            var values: [Int: Int] = [:]
            for field in format.fields {
                if compressed && field.number == 253 { continue }
                let wanted: Bool
                switch format.message {
                case 0: wanted = field.number == 0
                case 20: wanted = [0, 1, 2, 6, 31, 73, 78].contains(field.number)
                case 34: wanted = field.number == 5
                default: wanted = false
                }
                guard wanted || field.number == 253, field.size <= 4 else {
                    try input.skip(field.size)
                    continue
                }
                let raw = try input.take(field.size, big: format.bigEndian)
                if field.number == 253 {
                    if field.size == 4, raw != 0xffff_ffff { stamp = raw }
                } else if format.message == 20 && field.number <= 1 {
                    if field.type == 5, field.size == 4, raw != 0x7fff_ffff {
                        values[field.number] = Int(Int32(truncatingIfNeeded: raw))
                    }
                } else if raw != (1 << (8 * field.size)) - 1 {
                    values[field.number] = raw
                }
            }
            try input.skip(format.extraBytes)
            if let stamp { lastStamp = stamp }
            if format.message == 0 { fileType = values[0] }
            guard let stamp, (0x1000_0000..<0xffff_ffff).contains(stamp) else { continue }
            if format.message == 34, let localTime = values[5], abs(localTime - stamp) <= 14 * 3600 {
                utcOffset = localTime - stamp
            }
            guard format.message == 20, let x = values[1], let y = values[0] else { continue }
            let lat = Double(y) * semicircle
            guard abs(lat) <= 90 else { continue }
            guard points.count < 300_000 else { throw Failure.tooLarge }
            let altitude = (values[78] ?? values[2]).map { Double($0) / 5 - 500 }
            let speed = (values[73] ?? values[6]).map { Double($0) / 1000 }
            points.append(TrackPoint(t: Double(stamp + epoch) * 1000, lon: Double(x) * semicircle,
                                     lat: lat, alt: altitude, speed: speed, acc: values[31].map { Double($0) }))
        }
        guard fileType == 4 else { throw Failure.notActivity }
        guard points.count >= 2 else { throw Failure.noTrack }
        var calendar = Calendar(identifier: .gregorian)
        if let utcOffset, let zone = TimeZone(secondsFromGMT: utcOffset) { calendar.timeZone = zone }
        let groups = Dictionary(grouping: points) { point in
            calendar.startOfDay(for: Date(timeIntervalSince1970: point.t / 1000))
        }
        let days = groups.keys.sorted().compactMap { date -> ImportedSkiDay? in
            let track = TrackAnalyzer.mergePoints([], with: groups[date] ?? []).points
            guard track.count >= 2 else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = c.year, let month = c.month, let day = c.day else { return nil }
            return ImportedSkiDay(date: String(format: "%04d-%02d-%02d", year, month, day),
                                  locationName: nil, source: "fit", points: track)
        }
        guard !days.isEmpty else { throw Failure.noTrack }
        return days
    }
}
