import ActivityKit
import Foundation
import os
import WidgetKit

/// Beheert de ActivityKit Live Activity (Vergrendelscherm & Dynamic Island) en de gedeelde WidgetKit-snapshot.
@MainActor
public final class LiveActivityManager {
    private static let logger = Logger(subsystem: "nl.skikaart.app", category: "LiveActivity")
    private static let widgetKind = "SkiDayWidget"

    private var activity: Activity<SkiDayActivityAttributes>?
    private var lastActivityUpdateAt: Date = .distantPast
    private var lastWidgetReloadAt: Date = .distantPast
    private var lastActivitySignature = ""
    private var lastWidgetSignature = ""

    public init() {}

    public func start(areaName: String, state: SkiDayActivityAttributes.ContentState, date: String) {
        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: true,
            state: state,
            forceReload: true
        )

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            Self.logger.notice("Live Activities zijn uitgeschakeld op dit toestel.")
            return
        }

        // Sluit eventuele oude activiteiten voordat een nieuwe opname start.
        let staleActivities = Activity<SkiDayActivityAttributes>.activities
        if !staleActivities.isEmpty {
            let emptyContent: ActivityContent<SkiDayActivityAttributes.ContentState>? = nil
            Task { @MainActor in
                for old in staleActivities {
                    await old.end(emptyContent, dismissalPolicy: .immediate)
                }
            }
        }

        let attributes = SkiDayActivityAttributes(areaName: areaName)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30 * 60))
        do {
            activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            lastActivityUpdateAt = Date()
            lastActivitySignature = signature(for: state)
        } catch {
            Self.logger.error("Kon Live Activity niet starten: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func update(areaName: String, state: SkiDayActivityAttributes.ContentState, date: String, force: Bool = false) {
        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: true,
            state: state,
            forceReload: force
        )

        let now = Date()
        let sig = signature(for: state)
        let importantChange = (sig != lastActivitySignature)
        guard force || importantChange || now.timeIntervalSince(lastActivityUpdateAt) >= 10 else {
            return
        }

        let current = activity ?? Activity<SkiDayActivityAttributes>.activities.first
        guard let current else { return }
        activity = current
        lastActivityUpdateAt = now
        lastActivitySignature = sig

        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(30 * 60))
        Task { @MainActor in
            await current.update(content)
        }
    }

    public func stop(areaName: String, finalState: SkiDayActivityAttributes.ContentState, date: String) {
        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: false,
            state: finalState,
            forceReload: true
        )

        let targets = Activity<SkiDayActivityAttributes>.activities
        activity = nil
        lastActivitySignature = ""
        guard !targets.isEmpty else { return }

        let content = ActivityContent(state: finalState, staleDate: nil)
        let dismissAt = Date().addingTimeInterval(5 * 60)
        Task { @MainActor in
            for item in targets {
                await item.end(content, dismissalPolicy: .after(dismissAt))
            }
        }
    }

    /// Houdt de Home Screen Widget actueel wanneer dagstatistieken laden zonder lopende opname.
    public func syncIdleSnapshot(date: String, areaName: String, stats: DayStats, lastActivityLabel: String?) {
        let state = SkiDayActivityAttributes.ContentState(
            startedAt: stats.startT.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? Date(),
            runCount: stats.runs.count,
            liftCount: stats.lifts.count,
            skiMeters: stats.skiMeters,
            verticalMeters: Int(stats.vertical.rounded()),
            topSpeedKmh: Int((stats.topSpeed * 3.6).rounded()),
            currentAltitude: stats.points.last?.alt.map { Int($0.rounded()) },
            lastActivityLabel: lastActivityLabel
        )
        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: false,
            state: state,
            forceReload: false
        )
    }

    private func saveWidgetSnapshot(
        date: String,
        areaName: String,
        isRecording: Bool,
        state: SkiDayActivityAttributes.ContentState,
        forceReload: Bool
    ) {
        let snapshot = SharedSkiDaySnapshot(
            date: date,
            areaName: areaName,
            isRecording: isRecording,
            startedAt: isRecording ? state.startedAt : nil,
            runCount: state.runCount,
            liftCount: state.liftCount,
            skiMeters: state.skiMeters,
            verticalMeters: state.verticalMeters,
            topSpeedKmh: state.topSpeedKmh,
            lastActivityLabel: state.lastActivityLabel,
            updatedAt: Date()
        )
        SkiDaySharedStore.save(snapshot)

        let now = Date()
        let sig = "\(date)|\(isRecording)|\(state.runCount)|\(state.liftCount)|\(Int(state.skiMeters / 100))|\(state.verticalMeters / 25)"
        if forceReload || (sig != lastWidgetSignature && now.timeIntervalSince(lastWidgetReloadAt) >= 30) {
            lastWidgetSignature = sig
            lastWidgetReloadAt = now
            WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
        }
    }

    private func signature(for state: SkiDayActivityAttributes.ContentState) -> String {
        "\(state.runCount)|\(state.liftCount)|\(state.lastActivityLabel ?? "")"
    }
}
