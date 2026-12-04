import ActivityKit
import Foundation
import os
import WidgetKit

/// Beheert de ActivityKit Live Activity (Vergrendelscherm & Dynamic Island) en de gedeelde WidgetKit-snapshot.
@MainActor
public final class LiveActivityManager {
    nonisolated private static let logger = Logger(subsystem: "nl.skikaart.app", category: "LiveActivity")
    private static let widgetKind = "SkiDayWidget"

    private var activityId: String?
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

        let staleDate = Date().addingTimeInterval(30 * 60)
        let sig = signature(for: state)

        Task { [weak self] in
            await Self.endAllActivities(finalState: nil, dismissAfterSeconds: nil)
            let createdId = Self.requestActivity(areaName: areaName, state: state, staleDate: staleDate)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.activityId = createdId
                self.lastActivityUpdateAt = Date()
                self.lastActivitySignature = sig
            }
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

        lastActivityUpdateAt = now
        lastActivitySignature = sig
        let wantedId = activityId
        let staleDate = now.addingTimeInterval(30 * 60)

        Task {
            await Self.updateActivity(id: wantedId, state: state, staleDate: staleDate)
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

        activityId = nil
        lastActivitySignature = ""

        Task {
            await Self.endAllActivities(finalState: finalState, dismissAfterSeconds: 5 * 60)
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

    // MARK: - Nonisolated ActivityKit-aanroepen (voorkomt Swift 6 data-race fouten op non-Sendable Activity)

    private nonisolated static func requestActivity(
        areaName: String,
        state: SkiDayActivityAttributes.ContentState,
        staleDate: Date
    ) -> String? {
        let attributes = SkiDayActivityAttributes(areaName: areaName)
        let content = ActivityContent(state: state, staleDate: staleDate)
        do {
            let created = try Activity.request(attributes: attributes, content: content, pushType: nil)
            return created.id
        } catch {
            logger.error("Kon Live Activity niet starten: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private nonisolated static func updateActivity(
        id: String?,
        state: SkiDayActivityAttributes.ContentState,
        staleDate: Date
    ) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let list = Activity<SkiDayActivityAttributes>.activities
        let target = id.flatMap { wanted in list.first(where: { $0.id == wanted }) } ?? list.first
        await target?.update(content)
    }

    private nonisolated static func endAllActivities(
        finalState: SkiDayActivityAttributes.ContentState?,
        dismissAfterSeconds: TimeInterval?
    ) async {
        let content: ActivityContent<SkiDayActivityAttributes.ContentState>? = finalState.map {
            ActivityContent(state: $0, staleDate: nil)
        }
        let policy: ActivityUIDismissalPolicy = dismissAfterSeconds.map {
            .after(Date().addingTimeInterval($0))
        } ?? .immediate
        for item in Activity<SkiDayActivityAttributes>.activities {
            await item.end(content, dismissalPolicy: policy)
        }
    }

    // MARK: - App Group WidgetKit-snapshot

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
