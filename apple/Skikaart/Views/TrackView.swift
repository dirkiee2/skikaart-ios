import SwiftUI
import UIKit

/// Tabblad "Mijn skidag": live opname starten/stoppen, directe live cijfers (ook bij vlakke testritten)
/// en een klikbare lijst van alle opgenomen dagen die openen in `SkiDayDetailView`.
struct TrackView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseOpacity = 1.0

    private var recorder: TrackRecorder { model.track }
    private var today: String { TrackAnalyzer.todayDateString() }
    private var liveStats: DayStats { recorder.liveStats }
    private var recordedDays: [String] { recorder.recordedDays }

    var body: some View {
        List {
            // 1. Start / Stop opname
            Section {
                if recorder.isRecording {
                    Button(role: .destructive) {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        model.stopSkiDay()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.circle.fill")
                            Text("Stop met opnemen")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(SkikaartColor.danger)
                    .controlSize(.large)
                    .accessibilityIdentifier("track.stopButton")
                } else {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        Task {
                            _ = await model.startSkiDay(askNotifications: true)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "record.circle")
                            Text("Start skidag")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("track.startButton")
                    .alert(
                        "Locatie voor Mijn skidag",
                        isPresented: Binding(
                            get: { recorder.startAlertMessage != nil },
                            set: { if !$0 { recorder.clearAlert() } }
                        )
                    ) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(recorder.startAlertMessage ?? "")
                    }
                }

                if recorder.isRecording {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(SkikaartColor.danger)
                            .frame(width: 9, height: 9)
                            .opacity(reduceMotion ? 1.0 : pulseOpacity)
                            .onAppear {
                                guard !reduceMotion else { return }
                                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                                    pulseOpacity = 0.3
                                }
                            }
                        if let started = recorder.startedAt {
                            HStack(spacing: 4) {
                                Text("Bezig ·")
                                    .foregroundStyle(SkikaartColor.danger)
                                Text(started, style: .timer)
                                    .foregroundStyle(SkikaartColor.danger)
                            }
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        } else {
                            Text("Bezig met opnemen…")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SkikaartColor.danger)
                        }
                        Spacer(minLength: 4)
                        if liveStats.currentSpeed >= 0.4 {
                            Text(TrackAnalyzer.formatKmh(liveStats.currentSpeed))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }

            // 2. Vandaag — live cijfers + direct naar kaart of volledig dagoverzicht
            Section {
                if recorder.livePoints.count < 2 {
                    Text(
                        recorder.isRecording
                            ? "Wachten op GPS-beweging… Zodra je beweegt verschijnen hier afstand, snelheid en je spoor."
                            : "Nog niets opgenomen vandaag. Tik op \"Start skidag\" als je de piste op gaat."
                    )
                    .foregroundStyle(.secondary)
                } else {
                    todayStatsGrid

                    NavigationLink {
                        SkiDayDetailView(model: model, date: today)
                    } label: {
                        Label("Bekijk volledig dagoverzicht, pistes & liften", systemImage: "chart.bar.doc.horizontal")
                            .font(.subheadline.weight(.medium))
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
                    Text("Je afstand, snelheid en spoor worden direct bijgehouden. Afdalingen en liften komen erbij zodra je minstens 30 m daalt of 40 m stijgt.")
                }
            }

            // 3. Opgenomen dagen (vandaag + eerdere dagen) — klikbaar naar SkiDayDetailView
            if !recordedDays.isEmpty {
                Section {
                    ForEach(recordedDays, id: \.self) { day in
                        NavigationLink {
                            SkiDayDetailView(model: model, date: day)
                        } label: {
                            recordedDayRow(day: day)
                        }
                        .accessibilityIdentifier("track.dayRow.\(day)")
                    }
                } header: {
                    Text("Opgenomen dagen")
                } footer: {
                    Text("Tik op een dag voor alle statistieken, de genomen pistes en liften en om de route op de kaart te bekijken.")
                }
            }

            Section {
                Text("De app gebruikt GPS zolang je opneemt; dat kost batterij. Met \"Altijd\" als locatietoestemming gaat het door met je telefoon in je zak, zie je live je voortgang op het toegangsscherm en krijg je meldingen van de familie.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle("Mijn skidag")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            model.scheduleTrackMatching()
            Task { await recorder.refreshDaySummaries() }
        }
    }

    @ViewBuilder
    private var todayStatsGrid: some View {
        if liveStats.hasSkiActivity {
            VStack(spacing: 12) {
                HStack {
                    MetricColumn(label: "Afdalingen", value: "\(liveStats.runs.count)")
                    Divider()
                    MetricColumn(label: "Skiën", value: TrackAnalyzer.formatDistance(liveStats.skiMeters))
                    Divider()
                    MetricColumn(label: "Hoogtemeters", value: "\(Int(liveStats.vertical.rounded())) m")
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
                        label: recorder.isRecording ? "Nu" : "Gemiddeld",
                        value: TrackAnalyzer.formatKmh(recorder.isRecording ? liveStats.currentSpeed : liveStats.avgMovingSpeed)
                    )
                    Divider()
                    MetricColumn(label: "Afdalingen", value: "\(liveStats.runs.count)")
                    Divider()
                    MetricColumn(
                        label: "Hoogste punt",
                        value: liveStats.maxAlt.map { "\(Int($0.rounded())) m" } ?? "–"
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func recordedDayRow(day: String) -> some View {
        let summary = recorder.daySummaries[day]
        let areaName = summary?.areaId.flatMap { model.area(byId: $0)?.n }
        let titleText = day == today
            ? "Vandaag · \(SkiDayDateFormatter.longDate(day))"
            : SkiDayDateFormatter.longDate(day)

        return HStack(spacing: 12) {
            Image(systemName: (summary?.runCount ?? 0) > 0 ? "figure.skiing.downhill" : "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: .circle)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(titleText)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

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

    private func dayRowSubtitle(summary: TrackDaySummary?, areaName: String?) -> String {
        guard let summary else { return "Tik voor statistieken en kaart" }
        var parts: [String] = []
        if let areaName {
            parts.append(areaName)
        }
        if summary.runCount > 0 {
            parts.append("\(summary.runCount) afd.")
            parts.append(TrackAnalyzer.formatDistance(summary.displayMeters))
            parts.append("\(Int(summary.vertical.rounded())) m ↓")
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
