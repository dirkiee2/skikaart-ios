import ActivityKit
import SwiftUI
import WidgetKit

private struct SkiDayActivityView: View {
    @Environment(\.activityFamily) private var family
    let areaName: String
    let state: SkiDayActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if family == .small {
            SmartStackSkiDayView(state: state)
        } else {
            LockScreenSkiDayView(areaName: areaName, state: state, isStale: isStale)
        }
    }
}

/// Live Activity (Vergrendelscherm) & Dynamic Island voor een actieve "Mijn skidag"-opname (#2).
struct SkiDayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiDayActivityAttributes.self) { context in
            SkiDayActivityView(areaName: context.attributes.areaName, state: context.state, isStale: context.isStale)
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
                        HStack(spacing: 8) {
                            if let last = context.state.lastActivityLabel, !last.isEmpty {
                                Label(last, systemImage: "flag.checkered")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if context.state.isRecording {
                                PauseControl(paused: context.state.pausedAt != nil)
                            }
                        }
                        // Vrij van de ronde hoeken van het eiland.
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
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
        // Eigen, compacte weergave in de Smart Stack van de Apple Watch.
        .supplementalActivityFamilies([.small])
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

private func formatDistance(_ meters: Double) -> String {
    DutchDistance.text(meters)
}
