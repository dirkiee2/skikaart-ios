import Compression
import Foundation
import Testing
@testable import Skikaart

@Suite("Slopes & GPX import en seizoensgeschiedenis")
struct TrackImportTests {
    // MARK: - Test-hulpprogramma om echte ZIP-archieven (Stored & Deflate met Data Descriptor) te bouwen

    private struct ZipEntryInput {
        let name: String
        let data: Data
        let deflate: Bool
        let useDataDescriptor: Bool
    }

    private func makeZip(_ entries: [ZipEntryInput]) -> Data {
        var archive = Data()
        var centralDir = Data()

        for entry in entries {
            let localOffset = UInt32(archive.count)
            let nameData = Data(entry.name.utf8)
            let payload: Data
            let method: UInt16
            if entry.deflate {
                payload = rawDeflate(entry.data)
                method = 8
            } else {
                payload = entry.data
                method = 0
            }
            let flags: UInt16 = entry.useDataDescriptor ? 0x0808 : 0x0800
            let compSize = UInt32(payload.count)
            let uncompSize = UInt32(entry.data.count)

            // Local File Header (PK\x03\x04)
            appendUInt32LE(&archive, 0x0403_4b50)
            appendUInt16LE(&archive, 20)
            appendUInt16LE(&archive, flags)
            appendUInt16LE(&archive, method)
            appendUInt16LE(&archive, 0)
            appendUInt16LE(&archive, 0)
            appendUInt32LE(&archive, 0) // CRC32 niet vereist door MiniZipReader
            appendUInt32LE(&archive, entry.useDataDescriptor ? 0 : compSize)
            appendUInt32LE(&archive, entry.useDataDescriptor ? 0 : uncompSize)
            appendUInt16LE(&archive, UInt16(nameData.count))
            appendUInt16LE(&archive, 0)
            archive.append(nameData)
            archive.append(payload)

            if entry.useDataDescriptor {
                appendUInt32LE(&archive, 0x0807_4b50)
                appendUInt32LE(&archive, 0)
                appendUInt32LE(&archive, compSize)
                appendUInt32LE(&archive, uncompSize)
            }

            // Central Directory Header (PK\x01\x02)
            appendUInt32LE(&centralDir, 0x0201_4b50)
            appendUInt16LE(&centralDir, 20)
            appendUInt16LE(&centralDir, 20)
            appendUInt16LE(&centralDir, flags)
            appendUInt16LE(&centralDir, method)
            appendUInt16LE(&centralDir, 0)
            appendUInt16LE(&centralDir, 0)
            appendUInt32LE(&centralDir, 0)
            appendUInt32LE(&centralDir, compSize)
            appendUInt32LE(&centralDir, uncompSize)
            appendUInt16LE(&centralDir, UInt16(nameData.count))
            appendUInt16LE(&centralDir, 0)
            appendUInt16LE(&centralDir, 0)
            appendUInt16LE(&centralDir, 0)
            appendUInt16LE(&centralDir, 0)
            appendUInt32LE(&centralDir, 0)
            appendUInt32LE(&centralDir, localOffset)
            centralDir.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDir.count)
        archive.append(centralDir)

        // End of Central Directory (PK\x05\x06)
        appendUInt32LE(&archive, 0x0605_4b50)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, 0)
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt16LE(&archive, UInt16(entries.count))
        appendUInt32LE(&archive, cdSize)
        appendUInt32LE(&archive, cdOffset)
        appendUInt16LE(&archive, 0)

        return archive
    }

    private func rawDeflate(_ input: Data) -> Data {
        let cap = max(input.count * 2, 1024)
        var out = Data(count: cap)
        let written: Int = input.withUnsafeBytes { srcRaw in
            guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return out.withUnsafeMutableBytes { dstRaw in
                guard let dstPtr = dstRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dstPtr, cap, srcPtr, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        out.count = written
        return out
    }

    private func appendUInt16LE(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    private func appendUInt32LE(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }

    /// Bouwt een realistische Slopes GPS.csv (1 lift omhoog + 1 afdaling omlaag in Gerlos).
    private func sampleSlopesCSV(startEpochSec: Double = 1_770_715_498.0) -> Data {
        var lines: [String] = []
        var t = startEpochSec
        // 1. Lift omhoog: 1800 m -> 2200 m in 360 s (elke 5 s)
        for i in 0...72 {
            let f = Double(i) / 72.0
            let lat = 47.244 + 0.014 * f
            let lon = 11.943 + 0.008 * f
            let alt = 1800.0 + 400.0 * f
            lines.append(String(format: "%.6f,%.6f,%.6f,%.6f,45.0,4.500000,3.5,2.5", t, lat, lon, alt))
            t += 5.0
        }
        // 2. Korte pauze bovenop (60 s)
        for _ in 0..<12 {
            lines.append(String(format: "%.6f,47.258000,11.951000,2200.000000,0.0,0.000000,3.5,2.5", t))
            t += 5.0
        }
        // 3. Afdaling: 2200 m -> 1800 m in 240 s (elke 5 s)
        for i in 0...48 {
            let f = Double(i) / 48.0
            let lat = 47.258 - 0.014 * f
            let lon = 11.951 + 0.010 * sin(f * .pi) - 0.008 * f
            let alt = 2200.0 - 400.0 * f
            lines.append(String(format: "%.6f,%.6f,%.6f,%.6f,210.0,11.500000,3.2,2.4", t, lat, lon, alt))
            t += 5.0
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func sampleSlopesArchive(
        date: String = "2026-02-10",
        locationName: String = "Gerlos,Zell am Ziller",
        startEpochSec: Double = 1_770_715_498.0,
        deflate: Bool = true
    ) -> Data {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <Activity start="\(date) 10:24:58 +0100" end="\(date) 14:46:18 +0100" locationName="\(locationName)" peakAltitude="2497" runCount="1">
          <actions />
        </Activity>
        """
        return makeZip([
            ZipEntryInput(name: "Metadata.xml", data: Data(xml.utf8), deflate: deflate, useDataDescriptor: true),
            ZipEntryInput(name: "GPS.csv", data: sampleSlopesCSV(startEpochSec: startEpochSec), deflate: deflate, useDataDescriptor: true),
        ])
    }

    // MARK: - Tests

    @Test("Leest een echt Deflate + Data-Descriptor .slopes-archief en herkent afdaling + lift")
    func parsesDeflatedSlopesArchive() throws {
        let archive = sampleSlopesArchive(deflate: true)
        let days = try TrackImportParser.parse(data: archive, fileName: "10_februari_2026_-_Gerlos.slopes")

        #expect(days.count == 1)
        let day = try #require(days.first)
        #expect(day.date == "2026-02-10")
        #expect(day.locationName == "Gerlos, Zell am Ziller")
        #expect(day.source == "slopes")
        #expect(day.points.count > 100)
        #expect(day.points.first?.t ?? 0 > 1_700_000_000_000)

        let stats = TrackAnalyzer.analyzeDay(day.points)
        #expect(stats.runs.count == 1)
        #expect(stats.lifts.count == 1)
        #expect(stats.vertical > 300)
        #expect(stats.topSpeed > 10.0)
    }

    @Test("Leest een geneste ZIP-bundel met meerdere .slopes-dagen tegelijk")
    func parsesNestedZipBackupOfMultipleSlopesDays() throws {
        let day1 = sampleSlopesArchive(date: "2026-02-10", locationName: "Gerlos,Zell am Ziller", startEpochSec: 1_770_715_498.0)
        let day2 = sampleSlopesArchive(date: "2026-02-11", locationName: "Ischgl", startEpochSec: 1_770_801_898.0)
        let bundle = makeZip([
            ZipEntryInput(name: "__MACOSX/._day1.slopes", data: Data([0x00, 0x05]), deflate: false, useDataDescriptor: false),
            ZipEntryInput(name: "Slopes/2026-02-10.slopes", data: day1, deflate: false, useDataDescriptor: false),
            ZipEntryInput(name: "Slopes/2026-02-11.slopes", data: day2, deflate: true, useDataDescriptor: false),
        ])

        let days = try TrackImportParser.parse(data: bundle, fileName: "Slopes-backup.zip")
        #expect(days.count == 2)
        let dates = Set(days.map(\.date))
        #expect(dates == Set(["2026-02-10", "2026-02-11"]))
    }

    @Test("Parseert GPX 1.1 met hoogte, tijdzone en splitst meerdaagse GPX netjes per dag")
    func parsesMultiDayGPX() throws {
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Test">
          <trk>
            <name>Zillertal Arena</name>
            <trkseg>
              <trkpt lat="47.2450" lon="11.9430"><ele>1800</ele><time>2026-02-10T10:00:00+01:00</time></trkpt>
              <trkpt lat="47.2460" lon="11.9440"><ele>1790</ele><time>2026-02-10T10:00:10.500+01:00</time><extensions><gpxtpx:speed>9.5</gpxtpx:speed></extensions></trkpt>
              <trkpt lat="47.2470" lon="11.9450"><ele>1780</ele><time>2026-02-11T10:00:00+01:00</time></trkpt>
              <trkpt lat="47.2480" lon="11.9460"><ele>1770</ele><time>2026-02-11T10:00:10+01:00</time></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """
        let days = try TrackImportParser.parse(data: Data(gpx.utf8), fileName: "vakantie.gpx")
        #expect(days.count == 2)
        #expect(days[0].date == "2026-02-10")
        #expect(days[0].locationName == "Zillertal Arena")
        #expect(days[0].source == "gpx")
        #expect(days[0].points[1].speed == 9.5)
        #expect(days[1].date == "2026-02-11")
    }

    @Test("TrackRecorder.importDays bewaart dag, koppelt gebied en voorkomt dubbele punten bij herimport")
    @MainActor
    func importDaysPersistsAndDeduplicates() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skikaart-import-test-\(UUID().uuidString)", isDirectory: true)
        let store = FileStore(rootURL: tempDir)
        let recorder = TrackRecorder(files: store)

        let parsed = try TrackImportParser.parse(data: sampleSlopesArchive(), fileName: "gerlos.slopes")
        let first = await recorder.importDays(parsed) { _ in "zillertal-arena" }
        #expect(first.addedDays == 1)
        #expect(first.mergedDays == 0)
        #expect(first.duplicateDays == 0)
        #expect(first.importedDates == ["2026-02-10"])
        #expect(recorder.days.contains("2026-02-10"))

        let summary = try #require(recorder.daySummaries["2026-02-10"])
        #expect(summary.areaId == "zillertal-arena")
        #expect(summary.locationName == "Gerlos, Zell am Ziller")
        #expect(summary.source == "slopes")
        #expect(summary.runCount == 1)
        #expect(summary.liftCount == 1)

        // Nogmaals importeren van exact hetzelfde bestand mag geen dubbele punten opleveren.
        let second = await recorder.importDays(parsed) { _ in "zillertal-arena" }
        #expect(second.addedDays == 0)
        #expect(second.mergedDays == 0)
        #expect(second.duplicateDays == 1)

        let snap = await recorder.loadDaySnapshot("2026-02-10")
        #expect(snap.points.count == parsed[0].points.count)
        #expect(snap.locationName == "Gerlos, Zell am Ziller")
        #expect(snap.source == "slopes")

        try? FileManager.default.removeItem(at: tempDir)
    }

    @Test("Groepeert skidagen per skiseizoen (september t/m augustus) en telt totalen op")
    func groupsDaysBySkiSeason() {
        #expect(TrackAnalyzer.seasonKey(for: "2026-02-10").id == "2025/2026")
        #expect(TrackAnalyzer.seasonKey(for: "2025-12-20").id == "2025/2026")
        #expect(TrackAnalyzer.seasonKey(for: "2026-11-15").id == "2026/2027")
        #expect(TrackAnalyzer.seasonKey(for: "2025-03-04").id == "2024/2025")

        let pts = TrackImportParser.parseSlopesCSV(sampleSlopesCSV())
        let stats = TrackAnalyzer.analyzeDay(pts)
        let summaries: [String: TrackDaySummary] = [
            "2026-02-10": TrackDaySummary(date: "2026-02-10", areaId: "gerlos", source: "slopes", stats: stats),
            "2025-12-22": TrackDaySummary(date: "2025-12-22", areaId: "ischgl", source: "slopes", stats: stats),
            "2025-02-14": TrackDaySummary(date: "2025-02-14", areaId: "soelden", source: "slopes", stats: stats),
        ]

        let seasons = TrackAnalyzer.groupBySeason(
            dates: ["2025-02-14", "2026-02-10", "2025-12-22"],
            summaries: summaries
        )

        #expect(seasons.count == 2)
        #expect(seasons[0].id == "2025/2026")
        #expect(seasons[0].dayCount == 2)
        #expect(seasons[0].days == ["2026-02-10", "2025-12-22"])
        #expect(seasons[0].totalRuns == 2)
        #expect(seasons[0].totalLifts == 2)
        #expect(seasons[0].totalVertical > 600)

        #expect(seasons[1].id == "2024/2025")
        #expect(seasons[1].dayCount == 1)
        #expect(seasons[1].days == ["2025-02-14"])
    }

    // Synthetische FIT-records, onafhankelijk gecontroleerd met fitdecode.
    @Test("Garmin · GPS, tijd, uitgebreide velden en gecomprimeerde tijdstempels")
    func garminActivities() throws {
        for encoded in [
            "DiBmCJ4AAAAuRklUkARAAAAAAAMAAQABAoQEBIYABAEAkJgLNUEAABQACf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgGQmAs1P8eWIQbuogiCLdQX5i0AAJAaAAAFbQGVmAs1vLmWIV3poghpLdQX//////////8FbQGamAs1OKyWIbTkoghQLdQXtC0AAJAaAAAFbUMAACIAAv0EhgUEhgOamAs1qqYLNXII",
            "DiBmCJ4AAAAuRklUkARAAAEAAAMAAQABAoQEBIYABAABNQuYkEEAAQAUCf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgE1C5iQIZbHPwii7gYtghfUAAAt5gAAGpAFbQE1C5iVIZa5vAii6V0taRfU//////////8FbQE1C5iaIZasOAii5LQtUBfUAAAttAAAGpAFbUMAAQAiAv0EhgUEhgM1C5iaNQumqvjI",
            "DiBmCLQAAAAuRklUEmNAAAAAAAMAAQABAoQEBIYABAEAkJgLNUEAABQACf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAkIAABQACAAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgGQmAs1P8eWIQbuogiCLdQX5i0AAJAaAAAFbdW8uZYhXemiCGkt1Bf//////////wVt2jisliG05KIIUC3UF7QtAACQGgAABW1DAAAiAAL9BIYFBIYDmpgLNaqmCzXRvQ=="
        ] {
            let data = try #require(Data(base64Encoded: encoded))
            let days = try TrackImportParser.parse(data: data, fileName: "activiteit.FIT")
            let day = try #require(days.first)
            #expect(day.source == "fit")
            #expect(day.date == "2018-03-14")
            try #require(day.points.count == 3)
            #expect(day.points[0].alt == 1850)
            #expect(day.points[0].speed == 6.8)
            #expect(day.points[1].alt == 1825)
            #expect(day.points[1].speed == 6.1)
            #expect(day.points[2].t - day.points[0].t == 10000)
            #expect(abs(day.points[0].lat - 47.2345) < 0.00001)
            #expect(abs(day.points[0].lon - 12.145) < 0.00001)
            let zip = makeZip([ZipEntryInput(name: "Garmin/123.fit", data: data, deflate: true, useDataDescriptor: true)])
            let extracted = try TrackImportParser.parse(data: zip, fileName: "Garmin.zip")
            #expect(days == extracted)
        }
    }

    @Test("Garmin · een route, binnenopname of beschadigd bestand maakt geen skidag")
    func invalidGarminActivities() throws {
        var damaged = try #require(Data(base64Encoded: "DiBmCJ4AAAAuRklUkARAAAAAAAMAAQABAoQEBIYABAEAkJgLNUEAABQACf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgGQmAs1P8eWIQbuogiCLdQX5i0AAJAaAAAFbQGVmAs1vLmWIV3poghpLdQX//////////8FbQGamAs1OKyWIbTkoghQLdQXtC0AAJAaAAAFbUMAACIAAv0EhgUEhgOamAs1qqYLNXII"))
        damaged[68] ^= 0x01
        let course = try #require(Data(base64Encoded: "DiBmCJ4AAAAuRklUkARAAAAAAAMAAQABAoQEBIYABgEAkJgLNUEAABQACf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgGQmAs1P8eWIQbuogiCLdQX5i0AAJAaAAAFbQGVmAs1vLmWIV3poghpLdQX//////////8FbQGamAs1OKyWIbTkoghQLdQXtC0AAJAaAAAFbUMAACIAAv0EhgUEhgOamAs1qqYLNdKx"))
        let indoor = try #require(Data(base64Encoded: "DiBmCJ4AAAAuRklUkARAAAAAAAMAAQABAoQEBIYABAEAkJgLNUEAABQACf0EhgAEhQEEhQIChAYChE4EhkkEhh8BAgMBAgGQmAs1////fwbuogiCLdQX5i0AAJAaAAAFbQGVmAs1////f13poghpLdQX//////////8FbQGamAs1////f7TkoghQLdQXtC0AAJAaAAAFbUMAACIAAv0EhgUEhgOamAs1qqYLNecK"))
        for data in [course, indoor, damaged, Data(damaged.prefix(8))] {
            #expect(throws: FITTrack.Failure.self) {
                try TrackImportParser.parse(data: data, fileName: "activiteit.fit")
            }
        }
    }

    private final class ResourceMarker: NSObject {}

    @Test("Garmin · proefbestand uit de ZIP levert na twee imports precies één dag op")
    @MainActor
    func importGarminExample() async throws {
        let url = try #require(Bundle(for: ResourceMarker.self).url(forResource: "Skikaart-proefdag-2018-03-14", withExtension: "zip"))
        let data = try Data(contentsOf: url)
        let days = try TrackImportParser.parse(data: data, fileName: url.lastPathComponent)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let store = FileStore(rootURL: temp)
        let recorder = TrackRecorder(files: store)
        let first = await recorder.importDays(days)
        let again = await recorder.importDays(days)
        #expect(first.addedDays == 1)
        #expect(again.duplicateDays == 1)
        let reopened = TrackRecorder(files: store)
        await reopened.loadInitialState()
        #expect(reopened.days == ["2018-03-14"])
        let day = await reopened.loadDaySnapshot("2018-03-14")
        #expect(day.source == "fit")
        #expect(day.points.count == 201)
        #expect(day.stats.totalSeconds == 1000)
        #expect(day.stats.runs.count == 2)
        #expect(day.stats.lifts.count == 2)
        await reopened.deleteDay("2018-03-14")
        #expect(reopened.days.isEmpty)
    }
}
