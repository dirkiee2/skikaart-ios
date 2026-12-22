import SwiftUI
import WidgetKit

struct SkiDayWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: SharedSkiDaySnapshot?
}

struct SkiDayTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SkiDayWidgetEntry {
        SkiDayWidgetEntry(
            date: Date(),
            snapshot: SharedSkiDaySnapshot(
                date: "2026-01-24",
                areaName: "Ischgl / Samnaun",
                isRecording: true,
                startedAt: Date().addingTimeInterval(-3600),
                runCount: 6,
                liftCount: 7,
                skiMeters: 18_400,
                verticalMeters: 3120,
                topSpeedKmh: 64,
                lastActivityLabel: "Piste 14 · Pardatschgrat"
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (SkiDayWidgetEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        completion(SkiDayWidgetEntry(date: Date(), snapshot: SkiDaySharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SkiDayWidgetEntry>) -> Void) {
        let now = Date()
        let entry = SkiDayWidgetEntry(date: now, snapshot: SkiDaySharedStore.load())
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

/// Home Screen Widget (klein & middel) voor "Mijn skidag" (#10).
struct SkiDayWidget: Widget {
    let kind = "SkiDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SkiDayTimelineProvider()) { entry in
            SkiDayWidgetEntryView(entry: entry)
                .environment(\.locale, .dutch)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Mijn skidag")
        .description("Bekijk je afdalingen, hoogtemeters en afstand van vandaag direct op je beginscherm.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Rode stip tijdens de opname, pauzeteken als de skidag op pauze staat.
struct RecordingMark: View {
    let paused: Bool

    var body: some View {
        if paused {
            Image(systemName: "pause.fill")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.orange)
                .accessibilityLabel("Op pauze")
        } else {
            Circle()
                .fill(.red)
                .frame(width: 7, height: 7)
                .accessibilityLabel("Opname actief")
        }
    }
}

private struct SkiDayWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SkiDayWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(URL(string: "skikaart://skidag"))
    }

    @ViewBuilder
    private var smallView: some View {
        if let snap = entry.snapshot, (snap.runCount > 0 || snap.displayMeters > 0 || snap.isRecording) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "figure.skiing.downhill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.blue)
                    Text("Skidag")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if snap.isRecording {
                        RecordingMark(paused: snap.pausedAt != nil)
                    }
                }

                Spacer(minLength: 0)

                Text(snap.verticalMeters > 0 ? "\(snap.verticalMeters) m ↓" : snap.formattedDistance)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                Text(
                    snap.runCount > 0
                        ? "\(snap.runCount) afd. · \(snap.formattedDistance)"
                        : "max \(snap.topSpeedKmh) km/u"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)

                Text(snap.areaName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.blue)
                Spacer(minLength: 0)
                Text("Mijn skidag")
                    .font(.headline)
                Text("Tik om je skidag te starten")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var mediumView: some View {
        if let snap = entry.snapshot, (snap.runCount > 0 || snap.displayMeters > 0 || snap.isRecording) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "figure.skiing.downhill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.blue)
                    Text("Mijn skidag · \(snap.areaName)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    if snap.isRecording, let start = snap.startedAt {
                        HStack(spacing: 4) {
                            RecordingMark(paused: snap.pausedAt != nil)
                            SkiClock.timer(from: start, pausedAt: snap.pausedAt)
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(snap.pausedAt == nil ? .red : .orange)
                        }
                    }
                }

                HStack(spacing: 12) {
                    widgetStat(label: "Afdalingen", value: "\(snap.runCount)")
                    widgetStat(label: "Afstand", value: snap.formattedDistance)
                    widgetStat(label: "Hoogte ↓", value: "\(snap.verticalMeters) m")
                    widgetStat(label: "Top", value: "\(snap.topSpeedKmh) km/u")
                }

                if let last = snap.lastActivityLabel, !last.isEmpty {
                    Text("Laatste: \(last)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            HStack(spacing: 14) {
                Image(systemName: "figure.skiing.downhill")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mijn skidag")
                        .font(.headline)
                    Text("Start je skidag om afdalingen, hoogtemeters en pistes bij te houden.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func widgetStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
