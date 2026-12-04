import SwiftUI
import UIKit

/// Tabblad "Mijn skidag": starten/stoppen (met Live Activity & Dynamic Island), dagstatistieken,
/// automatische piste- & liftherkenning (#3) als chronologische dag-tijdlijn en eerdere dagen.
struct TrackView: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseOpacity = 1.0

    private var recorder: TrackRecorder { model.track }
    private var isToday: Bool { recorder.selectedDate == TrackAnalyzer.todayDateString() }
    private var prevDays: [String] { recorder.days.filter { $0 != recorder.selectedDate } }

    var body: some View {
        List {
            Section {
                if isToday {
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
                                Text("Bezig · ")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SkikaartColor.danger)
                                Text(started, style: .timer)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SkikaartColor.danger)
                                    .monospacedDigit()
                            } else {
                                Text(liveStatusText)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SkikaartColor.danger)
                                    .monospacedDigit()
                            }
                        }
                    }
                } else {
                    Button {
                        recorder.selectDay(TrackAnalyzer.todayDateString())
                    } label: {
                        Label("Naar vandaag", systemImage: "calendar")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                }
            }

            Section(isToday ? "Vandaag" : formatLongDate(recorder.selectedDate)) {
                if recorder.points.count < 3 {
                    Text(
                        isToday
                            ? "Nog niets opgenomen. Tik op \"Start skidag\" als je de piste op gaat."
                            : "Geen gegevens voor deze dag."
                    )
                    .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 12) {
                        HStack {
                            MetricColumn(label: "Afdalingen", value: "\(recorder.stats.runs.count)")
                            Divider()
                            MetricColumn(label: "Skiën", value: formatDist(recorder.stats.skiMeters))
                            Divider()
                            MetricColumn(label: "Hoogtemeters", value: "\(Int(recorder.stats.vertical.rounded())) m")
                        }
                        Divider()
                        HStack {
                            MetricColumn(label: "Topsnelheid", value: TrackAnalyzer.formatKmh(recorder.stats.topSpeed))
                            Divider()
                            MetricColumn(label: "Liften", value: "\(recorder.stats.lifts.count)")
                            Divider()
                            MetricColumn(label: "Op de latten", value: TrackAnalyzer.formatDuration(recorder.stats.skiSeconds))
                        }
                    }
                    .padding(.vertical, 4)

                    if recorder.points.count >= 2 {
                        Toggle(
                            "Toon GPS-spoor op de kaart",
                            isOn: Binding(
                                get: { model.showTrackOnMap },
                                set: { model.setShowTrackOnMap($0) }
                            )
                        )
                    }
                }
            }

            if !recorder.timelineSegments.isEmpty {
                Section {
                    let segments = recorder.timelineSegments
                    let runIndexMap = Dictionary(
                        uniqueKeysWithValues: recorder.stats.runs.enumerated().map { ($0.element.id, $0.offset + 1) }
                    )
                    ForEach(segments) { seg in
                        let match = model.trackMatches[seg.id]
                        Button {
                            model.showTrackSegmentOnMap(seg, match: match)
                        } label: {
                            timelineRow(
                                segment: seg,
                                runNumber: runIndexMap[seg.id],
                                match: match
                            )
                        }
                        .tint(.primary)
                        .accessibilityIdentifier("track.timeline.\(seg.id)")
                    }
                } header: {
                    HStack {
                        Text("Dag-tijdlijn")
                        if model.isMatchingTrack {
                            Spacer()
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }
                } footer: {
                    Text("Herkende pistes worden automatisch afgevinkt in je skigebied. Tik op een onderdeel om het op de kaart te bekijken.")
                }
            }

            if !prevDays.isEmpty {
                Section("Eerdere dagen") {
                    ForEach(prevDays, id: \.self) { day in
                        Button {
                            recorder.selectDay(day)
                        } label: {
                            HStack {
                                Text(formatLongDate(day))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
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
        }
    }

    @ViewBuilder
    private func timelineRow(segment: TrackSegment, runNumber: Int?, match: TrackSegmentMatch?) -> some View {
        HStack(spacing: 12) {
            if segment.kind == .run {
                if let match, let colorHex = match.colorHex, let shape = match.shape {
                    PisteBadge(
                        label: match.ref.isEmpty ? "P" : match.ref,
                        colorHex: colorHex,
                        shape: shape,
                        accessibilityText: match.difficultyLabel ?? "Piste"
                    )
                } else {
                    Text("\(runNumber ?? 1)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.secondary.opacity(0.14), in: .circle)
                }
            } else {
                Image(systemName: LiftSymbol.systemName(for: match?.liftType ?? "chair_lift"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color.accentColor.opacity(0.12), in: .circle)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(timelineTitle(segment: segment, runNumber: runNumber, match: match))
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if segment.kind == .lift {
                        Text("↑")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(timelineSubtitle(segment: segment, match: match))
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

    private func timelineTitle(segment: TrackSegment, runNumber: Int?, match: TrackSegmentMatch?) -> String {
        if let match {
            return match.name
        }
        if segment.kind == .lift {
            return "Liftrit"
        }
        return "Afdaling \(runNumber ?? 1)"
    }

    private func timelineSubtitle(segment: TrackSegment, match: TrackSegmentMatch?) -> String {
        let time = formatTime(segment.startT)
        if segment.kind == .lift {
            let mins = max(1, Int(((segment.endT - segment.startT) / 60_000.0).rounded()))
            let vert = Int(segment.vertical.rounded())
            if let typeLabel = match?.typeLabel {
                return "\(time) · \(typeLabel) · \(vert) m ↑ · \(mins) min"
            }
            return "\(time) · \(vert) m ↑ · \(mins) min"
        }
        let dist = formatDist(segment.meters)
        let vert = Int(segment.vertical.rounded())
        let speed = TrackAnalyzer.formatKmh(segment.topSpeed)
        return "\(time) · \(dist) · \(vert) m ↓ · max \(speed)"
    }

    private var liveStatusText: String {
        if let endT = recorder.stats.endT {
            return "Bezig met opnemen · laatste punt \(formatTime(endT))"
        }
        return "Bezig met opnemen…"
    }

    private func formatDist(_ m: Double) -> String {
        if m >= 1000 { return String(format: "%.1f km", m / 1000.0) }
        return "\(Int(m.rounded())) m"
    }

    private func formatTime(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "nl_NL")
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000.0))
    }

    private func formatLongDate(_ iso: String) -> String {
        let inFmt = DateFormatter()
        inFmt.dateFormat = "yyyy-MM-dd"
        guard let date = inFmt.date(from: iso) else { return iso }
        let outFmt = DateFormatter()
        outFmt.locale = Locale(identifier: "nl_NL")
        outFmt.dateFormat = "EEEE d MMMM"
        return outFmt.string(from: date).capitalized
    }
}
