import Foundation

/// Eén beeld van de bergaf vullende piste: het gevulde deel, de kop en de stand.
public struct RunFillFrame: Equatable, Sendable {
    /// Gevulde stukken, elk met minstens 2 punten ([lon, lat]).
    public let lines: [[[Double]]]
    /// Eerste punt van de reeks.
    public let start: [Double]
    /// Kop van de vulling; nil bij voortgang 0 of 1.
    public let head: [Double]?
    /// Hoogte bij de kop (m).
    public let altitude: Double
    /// Afgelegde afstand (m).
    public let distance: Double

    public init(
        lines: [[[Double]]],
        start: [Double],
        head: [Double]?,
        altitude: Double,
        distance: Double
    ) {
        self.lines = lines
        self.start = start
        self.head = head
        self.altitude = altitude
        self.distance = distance
    }
}

/// Pure geometrie voor de pistekiezer: profielreeks + voortgang → gevulde lijn, kop en GeoJSON.
public enum RunFillGeometry {
    public static let emptyGeoJSON: String = MapSourcesSnapshot.emptyGeoJSON

    public static func frame(series: ProfileSeries, progress: Double) -> RunFillFrame? {
        let n = series.points.count
        guard n >= 2,
              series.distances.count == n,
              series.heights.count == n,
              let total = series.distances.last,
              total > 0
        else { return nil }

        let clamped = min(max(progress, 0), 1)
        let target = clamped * total
        let d = series.distances

        // Stukken: [start, einde) per stuk, gesplitst op de breakindices.
        let starts = [0] + series.breaks.filter { $0 > 0 && $0 < n }
        var lines: [[[Double]]] = []
        for (k, s) in starts.enumerated() {
            let e = k + 1 < starts.count ? starts[k + 1] : n
            var line: [[Double]] = []
            var i = s
            while i < e, d[i] <= target {
                line.append(series.points[i])
                i += 1
            }
            if !line.isEmpty, i < e, target > d[i - 1] {
                let f = (target - d[i - 1]) / (d[i] - d[i - 1])
                line.append(lerp(series.points[i - 1], series.points[i], f))
            }
            if line.count >= 2 { lines.append(line) }
        }

        // Kop en hoogte: laatste punt met afstand <= target, geïnterpoleerd naar het volgende
        // punt als dat in hetzelfde stuk ligt.
        var last = 0
        while last + 1 < n, d[last + 1] <= target { last += 1 }
        let nextInSegment = last + 1 < n && !starts.contains(last + 1)
        let point: [Double]
        let altitude: Double
        if nextInSegment, d[last + 1] > d[last] {
            let f = (target - d[last]) / (d[last + 1] - d[last])
            point = lerp(series.points[last], series.points[last + 1], f)
            altitude = series.heights[last] + (series.heights[last + 1] - series.heights[last]) * f
        } else {
            point = series.points[last]
            altitude = series.heights[last]
        }

        return RunFillFrame(
            lines: lines,
            start: series.points[0],
            head: clamped > 0 && clamped < 1 ? point : nil,
            altitude: altitude,
            distance: target
        )
    }

    public static func geoJSON(_ frame: RunFillFrame, colorHex: String) -> String {
        var features: [[String: Any]] = frame.lines.map { line in
            [
                "type": "Feature",
                "properties": ["color": colorHex],
                "geometry": ["type": "LineString", "coordinates": line],
            ]
        }
        features.append(pointFeature(frame.start, role: "start"))
        if let head = frame.head {
            features.append(pointFeature(head, role: "head"))
        }
        let root: [String: Any] = ["type": "FeatureCollection", "features": features]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8)
        else { return emptyGeoJSON }
        return json
    }

    /// t < 0.5: 2t², anders 1 - (-2t + 2)² / 2.
    public static func easeInOut(_ t: Double) -> Double {
        if t < 0.5 { return 2 * t * t }
        let u = -2 * t + 2
        return 1 - u * u / 2
    }

    private static func pointFeature(_ coordinate: [Double], role: String) -> [String: Any] {
        [
            "type": "Feature",
            "properties": ["role": role],
            "geometry": ["type": "Point", "coordinates": coordinate],
        ]
    }

    /// Het hoogste punt van de reeks: anker voor het label bij een piste die als vlak getekend is. De punten van
    /// zo'n profiel lopen langs de omtrek, dus het eerste punt is niet per se de start bovenaan.
    public static func highestPoint(series: ProfileSeries) -> [Double]? {
        guard series.points.count == series.heights.count,
              let top = series.heights.indices.max(by: { series.heights[$0] < series.heights[$1] })
        else { return nil }
        return series.points[top]
    }

    /// Starthoogte voor kaartjes, label en details: het begin van een lijn (het profiel loopt bergaf),
    /// of het hoogste punt van een piste die als vlak getekend is.
    public static func startAltitude(series: ProfileSeries, isArea: Bool) -> Double? {
        isArea ? series.heights.max() : series.heights.first
    }

    private static func lerp(_ a: [Double], _ b: [Double], _ f: Double) -> [Double] {
        [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f]
    }
}
