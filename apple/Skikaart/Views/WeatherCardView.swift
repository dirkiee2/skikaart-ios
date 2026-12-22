import SwiftUI

/// Compacte weer- en sneeuwkaart in het gebiedsoverzicht (#6), uitklapbaar naar 5-daagse bergverwachting.
struct WeatherSummaryRow: View {
    let weather: WeatherSnapshot
    let onTap: () -> Void

    private var tempSummary: String {
        let topStr = "\(Int(weather.summit.temperatureC.rounded()))°"
        if let valley = weather.valley {
            let botStr = "\(Int(valley.temperatureC.rounded()))°"
            return "Top \(topStr) · Dal \(botStr)"
        }
        return topStr
    }

    private var snowBadgeText: String? {
        if weather.freshSnow72hCm >= 2 {
            return "+\(weather.freshSnow72hCm) cm 72u"
        }
        if let depth = weather.summit.snowDepthCm, depth > 0 {
            return "\(depth) cm sneeuw"
        }
        return nil
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                WeatherIconView(code: weather.summit.weatherCode, font: .system(size: 24, weight: .medium))
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(tempSummary)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                        if let snow = snowBadgeText {
                            Text(snow)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14), in: .capsule)
                        }
                    }

                    Text("\(WMOWeather.label(for: weather.summit.weatherCode)) · wind \(Int(weather.summit.windSpeedKmh.rounded())) km/u")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                    if weather.isStale {
                        Text("Opgehaald \(Date(timeIntervalSince1970: weather.fetchedAt / 1000), style: .relative) geleden")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SkikaartColor.warn)
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 2)
        }
        .tint(.primary)
        .accessibilityIdentifier("area.weatherButton")
    }
}

/// Weer-icoon met goed contrast in zowel lichte als donkere modus (voorkomt witte wolken op lichte kaarten).
private struct WeatherIconView: View {
    let code: Int
    let font: Font

    var body: some View {
        let name = WMOWeather.symbolName(for: code)
        switch code {
        case 3, 45, 48:
            Image(systemName: name)
                .font(font)
                .foregroundStyle(.secondary)
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
            Image(systemName: name)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.secondary, Color.blue)
                .font(font)
        case 71, 73, 75, 77, 85, 86:
            Image(systemName: name)
                .font(font)
                .foregroundStyle(Color.cyan)
        default:
            Image(systemName: name)
                .symbolRenderingMode(.multicolor)
                .font(font)
        }
    }
}

/// Uitgebreid weer- & sneeuwbericht per skigebied: top vs. dal, sneeuwhoogte, wind en 5-daagse verwachting.
struct WeatherDetailView: View {
    @Bindable var model: AppModel
    let area: SkiArea

    var body: some View {
        List {
            if let weather = model.activeWeather {
                Section("Nu op de berg") {
                    HStack(spacing: 12) {
                        elevationTile(
                            title: "Top",
                            elevation: weather.summitElevation,
                            data: weather.summit
                        )
                        if let valley = weather.valley {
                            Divider()
                            elevationTile(
                                title: "Dal",
                                elevation: weather.valleyElevation,
                                data: valley
                            )
                        }
                    }
                    .padding(.vertical, 4)

                    if weather.freshSnow72hCm > 0 {
                        Label(
                            "Komende 72 uur: +\(weather.freshSnow72hCm) cm verse sneeuw verwacht op de top.",
                            systemImage: "snowflake"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }
                }

                Section("Details op de top") {
                    LabeledContent("Weer", value: WMOWeather.label(for: weather.summit.weatherCode))
                    LabeledContent("Wind", value: "\(Int(weather.summit.windSpeedKmh.rounded())) km/u")
                    if let gusts = weather.summit.windGustsKmh, gusts > weather.summit.windSpeedKmh + 5 {
                        LabeledContent("Windstoten", value: "\(Int(gusts.rounded())) km/u")
                    }
                    if let depth = weather.summit.snowDepthCm {
                        LabeledContent("Sneeuwhoogte", value: "\(depth) cm")
                    }
                    if let vDepth = weather.valley?.snowDepthCm {
                        LabeledContent("Sneeuwhoogte dal", value: "\(vDepth) cm")
                    }
                }
                .monospacedDigit()

                if !weather.days.isEmpty {
                    Section("5-daagse verwachting (top)") {
                        ForEach(Array(weather.days.enumerated()), id: \.element.id) { idx, day in
                            dailyRow(day: day, isToday: idx == 0)
                        }
                    }
                }

                Section {
                    Text("Weer en sneeuw via [Open-Meteo](https://open-meteo.com/) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Berekend op de dal- en tophoogte van \(area.n). Bijgewerkt om \(formatUpdated(weather.fetchedAt)).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if model.isLoadingWeather {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Bergweer laden…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Geen weergegevens", systemImage: "cloud.slash")
                } description: {
                    Text("Kon het bergweer voor \(area.n) niet ophalen. Controleer je internetverbinding.")
                } actions: {
                    Button("Opnieuw proberen") {
                        model.refreshActiveWeather(force: true)
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle("Weer · \(area.n)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.refreshActiveWeather(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Ververs weerbericht")
            }
        }
    }

    private func elevationTile(title: String, elevation: Int?, data: ElevationWeather) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let elevation {
                    Text("\(elevation) m")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 8) {
                WeatherIconView(code: data.weatherCode, font: .title2)
                Text("\(Int(data.temperatureC.rounded()))°")
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
            }

            Text("Wind \(Int(data.windSpeedKmh.rounded())) km/u")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dailyRow(day: DailyWeather, isToday: Bool) -> some View {
        HStack(spacing: 12) {
            Text(isToday ? "Vandaag" : formatWeekday(day.date))
                .font(.subheadline.weight(isToday ? .semibold : .regular))
                .frame(width: 84, alignment: .leading)

            WeatherIconView(code: day.weatherCode, font: .body)
                .frame(width: 24)

            if day.snowfallSumCm >= 0.5 {
                Text("+\(Int(day.snowfallSumCm.rounded())) cm")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .monospacedDigit()
            } else {
                Text("\(Int(day.windMaxKmh.rounded())) km/u")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 4)

            Text("\(Int(day.tempMinC.rounded()))° / \(Int(day.tempMaxC.rounded()))°")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 2)
    }

    private func formatWeekday(_ iso: String) -> String {
        let inFmt = DateFormatter()
        inFmt.dateFormat = "yyyy-MM-dd"
        guard let date = inFmt.date(from: iso) else { return iso }
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "nl_NL")
        outFmt.dateFormat = "EEEE"
        return outFmt.string(from: date).capitalized
    }

    private func formatUpdated(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000.0))
    }
}
