import ActivityKit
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
                            Text(context.state.startedAt, style: .timer)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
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
                        if let last = context.state.lastActivityLabel, !last.isEmpty {
                            HStack(spacing: 5) {
                                Image(systemName: "flag.checkered")
                                    .font(.caption2)
                                Text(last)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "figure.skiing.downhill")
                        .foregroundStyle(.cyan)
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
                Image(systemName: "figure.skiing.downhill")
                    .foregroundStyle(.cyan)
            }
            .widgetURL(URL(string: "skikaart://skidag"))
            .keylineTint(.cyan)
        }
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
                        Circle()
                            .fill(.red)
                            .frame(width: 7, height: 7)
                        Text(state.startedAt, style: .timer)
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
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
    if meters >= 1000 {
        return String(format: "%.1f km", meters / 1000.0)
    }
    return "\(Int(meters.rounded())) m"
}
