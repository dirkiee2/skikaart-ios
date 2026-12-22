import SwiftUI

/// Weergave op het toegangsscherm. Hoogstens 160 punten hoog.
struct LockScreenSkiDayView: View {
    let areaName: String
    let state: SkiDayActivityAttributes.ContentState
    var isStale = false

    private var noteSymbol: String {
        if state.pausedAt != nil { return "pause.fill" }
        return isStale ? "location.slash" : "sparkles"
    }

    private var note: String? {
        if state.pausedAt != nil { return "Op pauze. Er wordt niets opgenomen." }
        if isStale { return "Al even geen nieuwe GPS-meting" }
        return state.lastActivityLabel.flatMap { $0.isEmpty ? nil : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.cyan)
                Text(areaName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer()
                if state.isRecording {
                    HStack(spacing: 5) {
                        RecordingMark(paused: state.pausedAt != nil)
                        SkiClock.timer(from: state.startedAt, pausedAt: state.pausedAt)
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(state.pausedAt == nil ? .white : .orange)
                            // Een lopende teller vraagt anders alle vrije ruimte van iOS.
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 64, alignment: .trailing)
                    }
                    PauseControl(paused: state.pausedAt != nil)
                } else {
                    Text("Gestopt")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }

            if state.runCount > 0 || state.verticalMeters > 0 {
                HStack(spacing: 12) {
                    lockMetric(label: "Afdalingen", value: "\(state.runCount)")
                    Divider().overlay(Color.white.opacity(0.2))
                    lockMetric(label: "Skiën", value: DutchDistance.text(state.displayMeters))
                    Divider().overlay(Color.white.opacity(0.2))
                    lockMetric(label: "Hoogte ↓", value: "\(state.verticalMeters) m")
                    if let alt = state.currentAltitude {
                        Divider().overlay(Color.white.opacity(0.2))
                        lockMetric(label: "Nu op", value: "\(alt) m")
                    }
                }
            } else {
                HStack(spacing: 12) {
                    lockMetric(label: "Afstand", value: DutchDistance.text(state.displayMeters))
                    Divider().overlay(Color.white.opacity(0.2))
                    lockMetric(label: "Snelheid", value: "\(state.currentSpeedKmh) km/u")
                    Divider().overlay(Color.white.opacity(0.2))
                    lockMetric(label: "Top", value: "\(state.topSpeedKmh) km/u")
                    if let alt = state.currentAltitude {
                        Divider().overlay(Color.white.opacity(0.2))
                        lockMetric(label: "Hoogte", value: "\(alt) m")
                    }
                }
            }

            if let note {
                HStack(spacing: 6) {
                    Image(systemName: noteSymbol)
                        .font(.caption2)
                        .foregroundStyle(noteSymbol == "sparkles" ? .cyan : .orange)
                    Text(note)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
        // De scheidingslijnen vullen anders alle hoogte die iOS aanbiedt.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func lockMetric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.68))
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Smart Stack op de Apple Watch: alleen de teller en de twee cijfers waar je op de lift naar kijkt.
struct SmartStackSkiDayView: View {
    let state: SkiDayActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RecordingMark(paused: state.pausedAt != nil)
                SkiClock.timer(from: state.startedAt, pausedAt: state.pausedAt)
                    .monospacedDigit()
                    .foregroundStyle(state.pausedAt == nil ? .white : .orange)
            }
            .font(.caption.weight(.semibold))
            Text(DutchDistance.text(state.displayMeters))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.cyan)
            Text(verbatim: "\(state.runCount) afd. · \(state.verticalMeters) m ↓")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }
}
