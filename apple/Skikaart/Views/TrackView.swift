import SwiftUI
import UIKit

/// Scherm "Mijn skidag": starten/stoppen op de achtergrond, dagstatistieken, afdalingen en eerdere dagen.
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
                            recorder.stop()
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
                                _ = await recorder.start(areaId: model.activeArea?.id)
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
                            Text(liveStatusText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SkikaartColor.danger)
                                .monospacedDigit()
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
                }
            }

            if !recorder.stats.runs.isEmpty {
                Section("Afdalingen") {
                    ForEach(Array(recorder.stats.runs.enumerated()), id: \.element.id) { idx, seg in
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                                .background(.secondary.opacity(0.14), in: .circle)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Afdaling \(idx + 1)")
                                    .font(.body.weight(.medium))
                                Text("\(formatTime(seg.startT)) · \(formatDist(seg.meters)) · \(Int(seg.vertical.rounded())) m ↓ · max \(TrackAnalyzer.formatKmh(seg.topSpeed))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .padding(.vertical, 2)
                    }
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
                Text("De app gebruikt GPS zolang je opneemt; dat kost batterij. Met \"Altijd\" als locatietoestemming gaat het door met je telefoon in je zak, en krijg je dan ook meldingen van de familie.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .safeAreaPadding(.bottom, 28)
        .navigationTitle("Mijn skidag")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            model.syncTrackOverlay()
        }
        .onChange(of: recorder.trackGeoJSON) { _, _ in
            model.syncTrackOverlay()
        }
        .onDisappear {
            model.clearTrackOverlay()
        }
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
