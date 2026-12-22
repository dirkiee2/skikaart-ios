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
        completion(SkiDayWidgetEntry(date: Date(), snapshot: SkiDaySharedStore.load()?.today()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SkiDayWidgetEntry>) -> Void) {
        let now = Date()
        let day = SkiDaySharedStore.load()?.today(at: now)
        var entries = [SkiDayWidgetEntry(date: now, snapshot: day)]
        // Na middernacht hoort de vorige skidag niet meer op de widget, ook als de app dicht blijft.
        if day != nil, let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0), matchingPolicy: .nextTime) {
            entries.append(SkiDayWidgetEntry(date: midnight, snapshot: nil))
        }
        // De app ververst de widget zelf bij nieuwe cijfers. Dit is alleen het vangnet.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(day?.isRecording == true ? 15 * 60 : 4 * 3600))))
    }
}

/// Widget voor "Mijn skidag" op het beginscherm en het toegangsscherm (#10).
struct SkiDayWidget: Widget {
    let kind = "SkiDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SkiDayTimelineProvider()) { entry in
            SkiDayWidgetEntryView(entry: entry)
                .environment(\.locale, .dutch)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Mijn skidag")
        .description("Bekijk je afdalingen, hoogtemeters en afstand van vandaag. Pauzeer of hervat direct vanaf je beginscherm.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct SkiDayWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SkiDayWidgetEntry

    var body: some View {
        SkiDayWidgetContent(family: family, day: entry.snapshot)
            .widgetURL(URL(string: "skikaart://skidag"))
    }
}
