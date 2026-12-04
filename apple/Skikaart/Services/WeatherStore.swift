import Foundation

/// Actuele weersomstandigheden op één hoogte (top of dal).
public struct ElevationWeather: Codable, Sendable, Equatable {
    public let temperatureC: Double
    public let weatherCode: Int
    public let windSpeedKmh: Double
    public let windGustsKmh: Double?
    public let snowDepthCm: Int?
    public let snowfallCm: Double?

    public init(
        temperatureC: Double,
        weatherCode: Int,
        windSpeedKmh: Double,
        windGustsKmh: Double? = nil,
        snowDepthCm: Int? = nil,
        snowfallCm: Double? = nil
    ) {
        self.temperatureC = temperatureC
        self.weatherCode = weatherCode
        self.windSpeedKmh = windSpeedKmh
        self.windGustsKmh = windGustsKmh
        self.snowDepthCm = snowDepthCm
        self.snowfallCm = snowfallCm
    }
}

/// Dagverwachting voor één dag (top- en eventueel daltemperaturen, sneeuwval en wind).
public struct DailyWeather: Codable, Sendable, Equatable, Identifiable {
    public var id: String { date }
    public let date: String
    public let weatherCode: Int
    public let tempMaxC: Double
    public let tempMinC: Double
    public let valleyTempMaxC: Double?
    public let valleyTempMinC: Double?
    public let snowfallSumCm: Double
    public let windMaxKmh: Double
    public let precipProbMax: Int?

    public init(
        date: String,
        weatherCode: Int,
        tempMaxC: Double,
        tempMinC: Double,
        valleyTempMaxC: Double? = nil,
        valleyTempMinC: Double? = nil,
        snowfallSumCm: Double,
        windMaxKmh: Double,
        precipProbMax: Int? = nil
    ) {
        self.date = date
        self.weatherCode = weatherCode
        self.tempMaxC = tempMaxC
        self.tempMinC = tempMinC
        self.valleyTempMaxC = valleyTempMaxC
        self.valleyTempMinC = valleyTempMinC
        self.snowfallSumCm = snowfallSumCm
        self.windMaxKmh = windMaxKmh
        self.precipProbMax = precipProbMax
    }
}

/// Weer- en sneeuwoverzicht voor één skigebied, opgehaald via Open-Meteo (geen API-sleutel nodig).
public struct WeatherSnapshot: Codable, Sendable, Equatable {
    public let areaId: String
    public let fetchedAt: Double
    public let summitElevation: Int?
    public let valleyElevation: Int?
    public let summit: ElevationWeather
    public let valley: ElevationWeather?
    public let days: [DailyWeather]

    public var freshSnow72hCm: Int {
        Int(days.prefix(3).reduce(0.0) { $0 + max(0, $1.snowfallSumCm) }.rounded())
    }

    public var todaySnowfallCm: Int {
        Int(max(0, days.first?.snowfallSumCm ?? 0).rounded())
    }

    public var isStale: Bool {
        (Date().timeIntervalSince1970 * 1000.0 - fetchedAt) > WeatherStore.cacheTTLMs
    }
}

/// Nederlandse omschrijving en SF Symbol voor WMO-weercodes van Open-Meteo.
public enum WMOWeather {
    public static func label(for code: Int) -> String {
        switch code {
        case 0: return "Helder"
        case 1: return "Overwegend helder"
        case 2: return "Licht bewolkt"
        case 3: return "Bewolkt"
        case 45, 48: return "Mist"
        case 51, 53, 55, 56, 57: return "Motregen"
        case 61, 63, 65, 66, 67: return "Regen"
        case 71, 85: return "Lichte sneeuw"
        case 73, 77: return "Sneeuwval"
        case 75, 86: return "Zware sneeuw"
        case 80, 81, 82: return "Buien"
        case 95, 96, 99: return "Onweer"
        default: return "Wisselend"
        }
    }

    public static func symbolName(for code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "snowflake"
        case 80, 81, 82: return "cloud.heavyrain.fill"
        case 95, 96, 99: return "cloud.bolt.fill"
        default: return "cloud.sun.fill"
        }
    }
}

/// Ruw Open-Meteo v1-antwoord (intern, ook direct testbaar zonder netwerk).
struct OpenMeteoPayload: Decodable, Sendable {
    struct Current: Decodable, Sendable {
        let temperature_2m: Double?
        let weather_code: Int?
        let wind_speed_10m: Double?
        let wind_gusts_10m: Double?
        let snow_depth: Double?
        let snowfall: Double?
    }

    struct Daily: Decodable, Sendable {
        let time: [String]?
        let weather_code: [Int]?
        let temperature_2m_max: [Double]?
        let temperature_2m_min: [Double]?
        let snowfall_sum: [Double]?
        let wind_speed_10m_max: [Double]?
        let precipitation_probability_max: [Int?]?
    }

    let elevation: Double?
    let current: Current?
    let daily: Daily?
}

/// Haalt gratis bergweer en sneeuwhoogte op per skigebied (top + dal) met 30 min geheugen- en schijfcache.
public actor WeatherStore {
    public static let cacheTTLMs: Double = 30 * 60 * 1000

    private let files: FileStore
    private let session: URLSession
    private var memoryCache: [String: WeatherSnapshot] = [:]

    public init(files: FileStore = .shared) {
        self.files = files
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        self.session = URLSession(configuration: cfg)
    }

    public func weather(for area: SkiArea, forceRefresh: Bool = false) async -> WeatherSnapshot? {
        guard area.p.count >= 2 else { return nil }
        let now = Date().timeIntervalSince1970 * 1000.0

        var fallback: WeatherSnapshot?
        if let mem = memoryCache[area.id] {
            if !forceRefresh && (now - mem.fetchedAt) < Self.cacheTTLMs {
                return mem
            }
            fallback = mem
        } else if let disk = await files.readJSON("weather/\(area.id).json", as: WeatherSnapshot.self) {
            memoryCache[area.id] = disk
            if !forceRefresh && (now - disk.fetchedAt) < Self.cacheTTLMs {
                return disk
            }
            fallback = disk
        }

        let lon = area.p[0]
        let lat = area.p[1]
        let topEle = area.top.map { Int($0.rounded()) }
        let botEle = area.bot.map { Int($0.rounded()) }
        let fetchValley = (topEle != nil && botEle != nil && abs((topEle ?? 0) - (botEle ?? 0)) >= 150)

        async let summitData = fetchOpenMeteo(lat: lat, lon: lon, elevation: topEle, includeDaily: true)
        async let valleyData: Data? = fetchValley ? fetchOpenMeteo(lat: lat, lon: lon, elevation: botEle, includeDaily: true) : nil

        guard let sData = await summitData else {
            return fallback
        }
        let vData = await valleyData

        guard let snapshot = Self.buildSnapshot(
            areaId: area.id,
            summitData: sData,
            valleyData: vData,
            summitElevation: topEle,
            valleyElevation: fetchValley ? botEle : nil,
            fetchedAt: now
        ) else {
            return fallback
        }

        memoryCache[area.id] = snapshot
        try? await files.writeJSON(snapshot, to: "weather/\(area.id).json")
        return snapshot
    }

    /// Zet ruwe Open-Meteo JSON om in een `WeatherSnapshot` (puur, unit-testbaar).
    public static func buildSnapshot(
        areaId: String,
        summitData: Data,
        valleyData: Data? = nil,
        summitElevation: Int? = nil,
        valleyElevation: Int? = nil,
        fetchedAt: Double = Date().timeIntervalSince1970 * 1000.0
    ) -> WeatherSnapshot? {
        let decoder = JSONDecoder()
        guard let summitPayload = try? decoder.decode(OpenMeteoPayload.self, from: summitData),
              let cur = summitPayload.current,
              let temp = cur.temperature_2m else {
            return nil
        }

        let valleyPayload = valleyData.flatMap { try? decoder.decode(OpenMeteoPayload.self, from: $0) }

        let summitWeather = ElevationWeather(
            temperatureC: temp,
            weatherCode: cur.weather_code ?? 0,
            windSpeedKmh: cur.wind_speed_10m ?? 0,
            windGustsKmh: cur.wind_gusts_10m,
            snowDepthCm: cur.snow_depth.map { Int(($0 * 100.0).rounded()) },
            snowfallCm: cur.snowfall
        )

        let valleyWeather: ElevationWeather?
        if let vCur = valleyPayload?.current, let vTemp = vCur.temperature_2m {
            valleyWeather = ElevationWeather(
                temperatureC: vTemp,
                weatherCode: vCur.weather_code ?? cur.weather_code ?? 0,
                windSpeedKmh: vCur.wind_speed_10m ?? 0,
                windGustsKmh: vCur.wind_gusts_10m,
                snowDepthCm: vCur.snow_depth.map { Int(($0 * 100.0).rounded()) },
                snowfallCm: vCur.snowfall
            )
        } else {
            valleyWeather = nil
        }

        var days: [DailyWeather] = []
        if let d = summitPayload.daily, let times = d.time {
            let vMax = valleyPayload?.daily?.temperature_2m_max
            let vMin = valleyPayload?.daily?.temperature_2m_min
            for i in 0..<times.count {
                let date = times[i]
                let code = (d.weather_code != nil && i < d.weather_code!.count) ? d.weather_code![i] : 0
                let tmax = (d.temperature_2m_max != nil && i < d.temperature_2m_max!.count) ? d.temperature_2m_max![i] : temp
                let tmin = (d.temperature_2m_min != nil && i < d.temperature_2m_min!.count) ? d.temperature_2m_min![i] : temp
                let snow = (d.snowfall_sum != nil && i < d.snowfall_sum!.count) ? d.snowfall_sum![i] : 0
                let wind = (d.wind_speed_10m_max != nil && i < d.wind_speed_10m_max!.count) ? d.wind_speed_10m_max![i] : 0
                let prob: Int? = (d.precipitation_probability_max != nil && i < d.precipitation_probability_max!.count)
                    ? d.precipitation_probability_max![i]
                    : nil
                let vtMax = (vMax != nil && i < vMax!.count) ? vMax![i] : nil
                let vtMin = (vMin != nil && i < vMin!.count) ? vMin![i] : nil
                days.append(DailyWeather(
                    date: date,
                    weatherCode: code,
                    tempMaxC: tmax,
                    tempMinC: tmin,
                    valleyTempMaxC: vtMax,
                    valleyTempMinC: vtMin,
                    snowfallSumCm: snow,
                    windMaxKmh: wind,
                    precipProbMax: prob
                ))
            }
        }

        let resolvedSummitEle = summitElevation ?? summitPayload.elevation.map { Int($0.rounded()) }
        let resolvedValleyEle = valleyElevation ?? valleyPayload?.elevation.map { Int($0.rounded()) }

        return WeatherSnapshot(
            areaId: areaId,
            fetchedAt: fetchedAt,
            summitElevation: resolvedSummitEle,
            valleyElevation: resolvedValleyEle,
            summit: summitWeather,
            valley: valleyWeather,
            days: days
        )
    }

    private func fetchOpenMeteo(lat: Double, lon: Double, elevation: Int?, includeDaily: Bool) async -> Data? {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,wind_gusts_10m,snow_depth,snowfall"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "5"),
        ]
        if includeDaily {
            items.append(URLQueryItem(
                name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,snowfall_sum,wind_speed_10m_max,precipitation_probability_max"
            ))
        }
        if let elevation {
            items.append(URLQueryItem(name: "elevation", value: "\(elevation)"))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return nil }
        do {
            let (data, resp) = try await session.data(from: url)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
