import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Live Activity (Vergrendelscherm) & Dynamic Island voor een actieve "Mijn skidag"-opname (#2).
struct SkiDayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiDayActivityAttributes.self) { context in
            LockScreenSkiDayView(
                areaName: context.attributes.areaName,
                state: context.state
            )
            .environment(\.locale, .dutch)
            .activityBackgroundTint(Color(red: 0.06, green: 0.10, blue: 0.16).opacity(0.88))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "skikaart://skidag"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "figure.skiing.downhill")
                                .foregroundStyle(.cyan)
                            Text(context.attributes.areaName)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        if context.state.isRecording {
                            SkiClock.timer(from: context.state.startedAt, pausedAt: context.state.pausedAt)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(context.state.pausedAt == nil ? .white : .orange)
                        } else {
                            Text("Gestopt")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if let alt = context.state.currentAltitude {
                            Label("\(alt) m", systemImage: "mountain.2.fill")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        if context.state.topSpeedKmh > 0 {
                            Text("max \(context.state.topSpeedKmh) km/u")
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.cyan)
                        }
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if context.state.runCount > 0 || context.state.verticalMeters > 0 {
                            HStack {
                                islandMetric(title: "Afdalingen", value: "\(context.state.runCount)")
                                Spacer()
                                islandMetric(title: "Skiën", value: formatDistance(context.state.displayMeters))
                                Spacer()
                                islandMetric(title: "Hoogte ↓", value: "\(context.state.verticalMeters) m")
                            }
                        } else {
                            HStack {
                                islandMetric(title: "Afstand", value: formatDistance(context.state.displayMeters))
                                Spacer()
                                islandMetric(title: "Nu", value: "\(context.state.currentSpeedKmh) km/u")
                                Spacer()
                                islandMetric(title: "Top", value: "\(context.state.topSpeedKmh) km/u")
                            }
                        }
                        HStack(spacing: 5) {
                            if let last = context.state.lastActivityLabel, !last.isEmpty {
                                Image(systemName: "flag.checkered")
                                    .font(.caption2)
                                Text(last)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if context.state.isRecording {
                                PauseControl(paused: context.state.pausedAt != nil)
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    islandSymbol(context.state)
                    if context.state.runCount > 0 {
                        Text("\(context.state.runCount)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                    } else if context.state.currentSpeedKmh > 0 {
                        Text("\(context.state.currentSpeedKmh)")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                    }
                }
            } compactTrailing: {
                Text(
                    context.state.verticalMeters > 0
                        ? "\(context.state.verticalMeters) m ↓"
                        : formatDistance(context.state.displayMeters)
                )
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
            } minimal: {
                islandSymbol(context.state)
            }
            .widgetURL(URL(string: "skikaart://skidag"))
            .keylineTint(.cyan)
        }
    }

    private func islandSymbol(_ state: SkiDayActivityAttributes.ContentState) -> some View {
        let paused = state.pausedAt != nil
        return Image(systemName: paused ? "pause.fill" : "figure.skiing.downhill")
            .foregroundStyle(paused ? .orange : .cyan)
            .accessibilityLabel(paused ? "Skidag op pauze" : "Skidag actief")
    }

    private func islandMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
    }
}

/// Pauzeert of hervat zonder de app te openen.
private struct PauseControl: View {
    let paused: Bool

    var body: some View {
        Group {
            if paused {
                Button(intent: ResumeSkiDayIntent()) { Label("Hervat", systemImage: "play.fill") }
                    .tint(.orange)
                    .accessibilityLabel("Hervat skidag")
            } else {
                Button(intent: PauseSkiDayIntent()) { Label("Pauze", systemImage: "pause.fill") }
                    .tint(.white)
                    .accessibilityLabel("Pauzeer skidag")
            }
        }
        .font(.caption.weight(.semibold))
        .buttonStyle(.bordered)
        .fixedSize()
    }
}

private struct LockScreenSkiDayView: View {
    let areaName: String
    let state: SkiDayActivityAttributes.ContentState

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
                            .foregroundStyle(.white)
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
                    lockMetric(label: "Skiën", value: formatDistance(state.displayMeters))
                    Divider().overlay(Color.white.opacity(0.2))
                    lockMetric(label: "Hoogte ↓", value: "\(state.verticalMeters) m")
                    if let alt = state.currentAltitude {
                        Divider().overlay(Color.white.opacity(0.2))
                        lockMetric(label: "Nu op", value: "\(alt) m")
                    }
                }
            } else {
                HStack(spacing: 12) {
                    lockMetric(label: "Afstand", value: formatDistance(state.displayMeters))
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

            if let last = state.lastActivityLabel, !last.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                        .foregroundStyle(.cyan)
                    Text(last)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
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

private func formatDistance(_ meters: Double) -> String {
    DutchDistance.text(meters)
}
