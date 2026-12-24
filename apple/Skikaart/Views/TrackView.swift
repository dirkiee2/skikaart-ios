import SwiftUI
import UIKit

/// Tabblad "Mijn skidag": live opname starten/stoppen, directe live cijfers,
/// Slopes/GPX-import en klikbare geschiedenis gegroepeerd per skiseizoen.
struct TrackView: View {
    @Bindable var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var showFileImporter = false

    private var recorder: TrackRecorder { model.track }
    private var today: String { TrackAnalyzer.todayDateString() }
    private var liveStats: DayStats { recorder.liveStats }
    private var recordedDays: [String] { recorder.recordedDays }
    private var seasons: [SkiSeasonSummary] {
        TrackAnalyzer.groupBySeason(dates: recordedDays, summaries: recorder.daySummaries)
    }

    private var startLabel: String {
        if recorder.isStarting { return "Locatie controleren…" }
        if recorder.interruptedSession != nil { return "Hervat opname" }
        return recorder.livePoints.isEmpty ? "Start skidag" : "Ga verder met vandaag"
    }

    /// Een lijst kleurt het symbool van een Label altijd in de accentkleur. Op een blauwe knop valt het dan weg.
    private func buttonLabel(_ title: String, symbol: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
    }

    private var recordingControls: some View {
        Section {
            if recorder.isRecording {
                VStack(alignment: .leading, spacing: 8) {
                    if recorder.isPaused {
                        Label("Op pauze", systemImage: "pause.circle.fill")
                            .foregroundStyle(SkikaartColor.warn)
                            .accessibilityIdentifier("track.pausedLabel")
                        Text("Er wordt niets opgenomen. Je iPhone herinnert je als je weer op pad gaat.")
                            .font(.subheadline)
                    } else if let fix = recorder.latestFix {
                        Label("Opname actief", systemImage: "record.circle.fill")
                            .foregroundStyle(SkikaartColor.danger)
                        Text("Laatste GPS-meting om \(fix.dutch(date: .omitted, time: .standard))")
                            .font(.subheadline)
                            .monospacedDigit()
                    } else {
                        Label("Wacht op GPS", systemImage: "location.magnifyingglass")
                        Text("Ga naar buiten en controleer of ‘Exacte locatie’ aanstaat.")
                            .font(.subheadline)
                    }
                    if let start = recorder.clockStart {
                        Text("Duur · \(SkiClock.timer(from: start, pausedAt: recorder.pausedAt))").monospacedDigit()
                    }
                    if model.family.creds != nil {
                        Label(!model.family.shareLocation ? "Live delen uit" : recorder.isPaused ? "Live delen op pauze" : "Live delen ingeschakeld",
                              systemImage: "person.2")
                            .font(.subheadline)
                    }
                }
                .font(.headline)
                if recorder.isPaused {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        model.resumeSkiDay()
                    } label: {
                        buttonLabel("Hervat skidag", symbol: "play.fill", color: .white)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("track.resumeButton")
                } else {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        model.pauseSkiDay()
                    } label: {
                        buttonLabel("Pauze", symbol: "pause.fill", color: .primary)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .accessibilityIdentifier("track.pauseButton")
                }
                Button(role: .destructive) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    model.stopSkiDay()
                } label: {
                    buttonLabel("Stop met opnemen", symbol: "stop.circle.fill", color: SkikaartColor.danger)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(SkikaartColor.danger)
                .controlSize(.large)
                .accessibilityIdentifier("track.stopButton")
            } else {
                if recorder.interruptedSession != nil {
                    Label("Opname onderbroken", systemImage: "pause.circle")
                        .font(.headline)
                    if let point = recorder.livePoints.last {
                        Text("Laatste opgeslagen punt om \(Date(timeIntervalSince1970: point.t / 1000), style: .time).")
                            .font(.subheadline)
                    }
                }
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task { _ = await model.startSkiDay() }
                } label: {
                    buttonLabel(startLabel, symbol: "record.circle", color: .white)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(recorder.isStarting)
                .accessibilityIdentifier("track.startButton")
                .alert(
                    "Mijn skidag",
                    isPresented: Binding(
                        get: { recorder.startAlertMessage != nil },
                        set: { if !$0 { recorder.clearAlert() } }
                    )
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Instellingen") { openURL(url) }
                    }
                    Button("Sluit", role: .cancel) {}
                } message: {
                    Text(recorder.startAlertMessage ?? "")
                }
                if recorder.interruptedSession != nil {
                    Button("Afronden zonder hervatten") { recorder.discardInterruption() }
                        .disabled(recorder.isStarting)
                }
            }
            if let warning = recorder.storageWarning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(SkikaartColor.warn)
            }
        }
    }

    @ViewBuilder private var watchWorkout: some View {
        let link = model.watchLink
        if link.hasWatch, AppleHealth.isAvailable {
            Section {
                Toggle(isOn: Binding(get: { link.recordsWorkout }, set: { on in Task { await link.setWorkout(on) } })) {
                    Label("Training op je Watch", systemImage: "applewatch")
                }
                .disabled(link.isChangingWorkout)
                .accessibilityIdentifier("track.watchWorkout")
                if let issue = link.workoutIssue {
                    Text(issue).font(.footnote).foregroundStyle(SkikaartColor.warn)
                }
            } footer: {
                Text("Je Watch start, pauzeert en stopt een skitraining samen met je skidag. Hij meet dan vaker je hartslag en gebruikt meer batterij. De training komt in Apple Gezondheid.")
            }
        }
    }

    var body: some View {
        List {
            // 0. Bevestigingsmelding na het importeren uit Slopes of GPX
            if let banner = model.importBannerMessage {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.green)
                        Text(banner)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        Button {
                            model.importBannerMessage = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Sluit melding")
                    }
                    .padding(.vertical, 2)
                }
            }

            recordingControls
            watchWorkout

            // 2. Vandaag — live cijfers + direct naar kaart of volledig dagoverzicht
            Section {
                if recorder.livePoints.count < 2 {
                    Text(
                        recorder.isPaused
                            ? "Nog geen spoor vandaag. Hervat de opname als je weer gaat skiën."
                            : recorder.isRecording
                            ? "Wachten op GPS-beweging… Zodra je beweegt verschijnen hier afstand, snelheid en je spoor."
                            : "Nog niets opgenomen vandaag. Tik op \"Start skidag\" als je de piste op gaat."
                    )
                    .foregroundStyle(.secondary)
                } else {
                    todayStatsGrid

                    NavigationLink(value: today) {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.bar.doc.horizontal")
                                .foregroundStyle(Color.accentColor)
                            Text("Bekijk volledig dagoverzicht, pistes & liften")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .accessibilityIdentifier("track.todayDetailLink")

                    Toggle(
                        "Toon GPS-spoor op de kaart",
                        isOn: Binding(
                            get: { model.showTrackOnMap },
                            set: { model.setShowTrackOnMap($0) }
                        )
                    )
                }
            } header: {
                Text("Vandaag")
            } footer: {
                if recorder.livePoints.count >= 2 && !liveStats.hasSkiActivity {
                    Text("Je cijfers worden om de paar seconden bijgewerkt. Afdalingen en liften komen erbij zodra je minstens 30 m daalt of 40 m stijgt.")
                }
            }

            // 3. Persoonlijke records over alle skidagen
            let records = SkiRecords.all(recorder.daySummaries.values)
            if !records.isEmpty {
                Section("Persoonlijke records") {
                    ForEach(records) { record in
                        NavigationLink(value: record.date) {
                            SkiRecordRow(record: record, detail: SkiDayDateFormatter.longDate(record.date))
                        }
                        .accessibilityIdentifier("track.record.\(record.id)")
                    }
                }
            }

            // 4. Geschiedenis gegroepeerd per skiseizoen
            if seasons.isEmpty {
                Section {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showFileImporter = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Importeer een skidag")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("Kies Garmin (.fit of .zip), Slopes of GPX in Bestanden.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("track.emptyImportButton")
                } header: {
                    Text("Geschiedenis")
                }
            } else {
                ForEach(Array(seasons.enumerated()), id: \.element.id) { index, season in
                    Section {
                        seasonSummaryRow(season: season)

                        ForEach(season.days, id: \.self) { day in
                            NavigationLink(value: day) {
                                recordedDayRow(day: day)
                            }
                            .accessibilityIdentifier("track.dayRow.\(day)")
                        }
                    } header: {
                        Text(season.title)
                    } footer: {
                        if index == seasons.count - 1 {
                            Text("Tik op een dag voor alle statistieken, de genomen pistes en liften en om de route op de kaart te bekijken. Gebruik Importeer rechtsboven voor Garmin FIT, Slopes of GPX.")
                        }
                    }
                }
            }

            Section {
                DisclosureGroup("Een Garmin-skidag importeren") {
                    Text("1. Open Garmin Connect in je browser. Open je ski-activiteit en kies bij het tandwiel voor het exporteren van het origineel.")
                    Text("2. Bewaar het ZIP- of FIT-bestand in Bestanden. Tik in Skidag op Importeer en kies je download.")
                    Text("3. Controleer het spoor en de datum. Skikaart berekent afdalingen en afstand zelf. De cijfers kunnen afwijken van Garmin.")
                    Text("Alleen het spoor met tijd, hoogte, snelheid en GPS-nauwkeurigheid wordt lokaal bewaard. Importeer je eigen opname. Sporen op dezelfde dag worden samengevoegd.")
                }
                .font(.subheadline)
                .accessibilityIdentifier("track.garminHelp")
                Text("De app gebruikt GPS tijdens je skidag, ook bij een vergrendeld scherm. Dat kost batterij. Deel je locatie alleen als je dat wilt via Familie.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("Mijn skidag")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.isImportingTracks {
                    ProgressView()
                        .accessibilityLabel("Bezig met importeren")
                } else {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showFileImporter = true
                    } label: {
                        Label("Importeer", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("track.importButton")
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: TrackImportParser.supportedContentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                Task {
                    await model.importTrackFiles(urls)
                }
            case .failure(let error):
                model.importErrorMessage = error.localizedDescription
            }
        }
        .alert(
            "Importeren mislukt",
            isPresented: Binding(
                get: { model.importErrorMessage != nil },
                set: { if !$0 { model.importErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.importErrorMessage ?? "")
        }
        .onAppear {
            model.scheduleTrackMatching()
            Task { await recorder.refreshDaySummaries() }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private var todayStatsGrid: some View {
        if liveStats.hasSkiActivity {
            VStack(spacing: 12) {
                HStack {
                    MetricColumn(label: "Afdalingen", value: "\(liveStats.runs.count)")
                    Divider()
                    MetricColumn(label: "Skiën", value: TrackAnalyzer.formatDistance(liveStats.skiMeters))
                    Divider()
                    MetricColumn(label: "Hoogtemeters", value: PisteFormat.altitude(liveStats.vertical))
                }
                Divider()
                HStack {
                    MetricColumn(label: "Topsnelheid", value: TrackAnalyzer.formatKmh(liveStats.effectiveTopSpeed))
                    Divider()
                    MetricColumn(label: "Liften", value: "\(liveStats.lifts.count)")
                    Divider()
                    MetricColumn(label: "Op de latten", value: TrackAnalyzer.formatDuration(liveStats.skiSeconds))
                }
            }
            .padding(.vertical, 4)
        } else {
            VStack(spacing: 12) {
                HStack {
                    MetricColumn(label: "Afstand", value: TrackAnalyzer.formatDistance(liveStats.totalMeters))
                    Divider()
                    MetricColumn(label: "Topsnelheid", value: TrackAnalyzer.formatKmh(liveStats.effectiveTopSpeed))
                    Divider()
                    MetricColumn(label: "Duur", value: TrackAnalyzer.formatDuration(liveStats.effectiveDurationSeconds))
                }
                Divider()
                HStack {
                    MetricColumn(
                        label: recorder.isRecording && !recorder.isPaused ? "Nu" : "Gemiddeld",
                        value: TrackAnalyzer.formatKmh(recorder.isRecording && !recorder.isPaused ? liveStats.currentSpeed : liveStats.avgMovingSpeed)
                    )
                    Divider()
                    MetricColumn(label: "Afdalingen", value: "\(liveStats.runs.count)")
                    Divider()
                    MetricColumn(
                        label: "Hoogste punt",
                        value: liveStats.maxAlt.map { PisteFormat.altitude($0) } ?? "–"
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func seasonSummaryRow(season: SkiSeasonSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                MetricColumn(
                    label: season.dayCount == 1 ? "Dag" : "Dagen",
                    value: "\(season.dayCount)"
                )
                Divider()
                MetricColumn(
                    label: season.hasSkiActivity ? "Skiën" : "Afstand",
                    value: TrackAnalyzer.formatDistance(season.totalMeters)
                )
                Divider()
                if season.hasSkiActivity {
                    MetricColumn(
                        label: "Hoogtemeters",
                        value: PisteFormat.altitude(season.totalVertical)
                    )
                } else {
                    MetricColumn(
                        label: "Topsnelheid",
                        value: TrackAnalyzer.formatKmh(season.topSpeed)
                    )
                }
            }

            let detail = seasonSummaryFootnote(season: season)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.vertical, 4)
    }

    private func seasonSummaryFootnote(season: SkiSeasonSummary) -> String {
        var parts: [String] = []
        if season.totalRuns > 0 {
            parts.append(season.totalRuns == 1 ? "1 afdaling" : "\(season.totalRuns) afdalingen")
        }
        if season.totalLifts > 0 {
            parts.append(season.totalLifts == 1 ? "1 lift" : "\(season.totalLifts) liften")
        }
        if season.hasSkiActivity && season.topSpeed > 0 {
            parts.append("top \(TrackAnalyzer.formatKmh(season.topSpeed))")
        }
        if let maxAlt = season.maxAlt, maxAlt > 0 {
            parts.append("max \(PisteFormat.altitude(maxAlt))")
        }
        return parts.joined(separator: " · ")
    }

    private func recordedDayRow(day: String) -> some View {
        let summary = recorder.daySummaries[day]
        let areaName = summary?.areaId.flatMap { model.area(byId: $0)?.n } ?? summary?.locationName
        let titleText = day == today
            ? "Vandaag · \(SkiDayDateFormatter.longDate(day))"
            : SkiDayDateFormatter.longDate(day)
        let sourceTag = sourceBadgeText(summary?.source)

        return HStack(spacing: 12) {
            Image(systemName: (summary?.runCount ?? 0) > 0 ? "figure.skiing.downhill" : "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(titleText)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let sourceTag {
                        Text(sourceTag)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: .capsule)
                    }
                }

                Text(dayRowSubtitle(summary: summary, areaName: areaName))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 2)
    }

    private func sourceBadgeText(_ source: String?) -> String? {
        switch source {
        case "slopes": return "Slopes"
        case "gpx": return "GPX"
        case "fit": return "Garmin FIT"
        default: return nil
        }
    }

    private func dayRowSubtitle(summary: TrackDaySummary?, areaName: String?) -> String {
        guard let summary else { return "Tik voor statistieken en kaart" }
        var parts: [String] = []
        if let areaName {
            parts.append(areaName)
        }
        if summary.runCount > 0 {
            parts.append("\(summary.runCount) afd.")
            parts.append(TrackAnalyzer.formatDistance(summary.displayMeters))
            parts.append("\(PisteFormat.altitude(summary.vertical)) ↓")
        } else {
            parts.append(TrackAnalyzer.formatDistance(summary.displayMeters))
            if summary.topSpeed > 0 {
                parts.append("max \(TrackAnalyzer.formatKmh(summary.topSpeed))")
            }
            if summary.durationSeconds > 0 {
                parts.append(TrackAnalyzer.formatDuration(summary.durationSeconds))
            }
        }
        return parts.joined(separator: " · ")
    }
}
