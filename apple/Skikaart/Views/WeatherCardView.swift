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
                Image(systemName: WMOWeather.symbolName(for: weather.summit.weatherCode))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 24, weight: .medium))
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
                    Text("Weer- en sneeuwgegevens via Open-Meteo (berekend op de dal- en tophoogte van \(area.n)). Bijgewerkt om \(formatUpdated(weather.fetchedAt)).")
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
                Image(systemName: WMOWeather.symbolName(for: data.weatherCode))
                    .symbolRenderingMode(.multicolor)
                    .font(.title2)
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

            Image(systemName: WMOWeather.symbolName(for: day.weatherCode))
                .symbolRenderingMode(.multicolor)
                .font(.body)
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
