import ActivityKit
import Foundation
import os
import UIKit
import WidgetKit

/// Beheert de ActivityKit Live Activity (Vergrendelscherm & Dynamic Island) en de gedeelde WidgetKit-snapshot.
/// Alle start-, update- en stop-operaties lopen geserialiseerd met generatieteller zodat snel starten/stoppen
/// nooit een achtergebleven Live Activity kan opleveren.
@MainActor
public final class LiveActivityManager {
    nonisolated private static let logger = Logger(subsystem: "nl.skikaart.app", category: "LiveActivity")
    private static let widgetKind = "SkiDayWidget"

    private var activityId: String?
    private var generation = 0
    private var isActiveSession = false
    private var operationTask: Task<Void, Never>?
    private var lastActivityUpdateAt: Date = .distantPast
    private var lastWidgetReloadAt: Date = .distantPast
    private var lastActivitySignature = ""
    private var lastWidgetSignature = ""
    private var lastWidgetEvent = ""

    public init() {}

    public func start(areaName: String, state: SkiDayActivityAttributes.ContentState, date: String, durationSeconds: Int = 0) {
        generation += 1
        let token = generation
        isActiveSession = true

        var activeState = state
        activeState.isRecording = true

        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: true,
            state: activeState,
            durationSeconds: durationSeconds,
            forceReload: true
        )

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            Self.logger.notice("Live Activities zijn uitgeschakeld op dit toestel.")
            return
        }

        let staleDate: Date? = Date().addingTimeInterval(30 * 60)
        let sig = signature(for: activeState)
        let prev = operationTask

        operationTask = Task { [weak self] in
            await prev?.value
            await Self.endAllActivities(finalState: nil)

            let stillCurrent = await MainActor.run { [weak self] in
                guard let self else { return false }
                return self.generation == token && self.isActiveSession
            }
            guard stillCurrent else { return }

            let createdId = Self.requestActivity(areaName: areaName, state: activeState, staleDate: staleDate)

            let accepted = await MainActor.run { [weak self] () -> Bool in
                guard let self, self.generation == token, self.isActiveSession else { return false }
                self.activityId = createdId
                self.lastActivityUpdateAt = Date()
                self.lastActivitySignature = sig
                return true
            }
            if !accepted, let createdId {
                await Self.endActivity(id: createdId, finalState: nil)
            }
        }
    }

    public func update(
        areaName: String,
        state: SkiDayActivityAttributes.ContentState,
        date: String,
        durationSeconds: Int = 0,
        force: Bool = false
    ) {
        guard isActiveSession else { return }
        var activeState = state
        activeState.isRecording = true

        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: true,
            state: activeState,
            durationSeconds: durationSeconds,
            forceReload: force
        )

        let now = Date()
        let sig = signature(for: activeState)
        let importantChange = (sig != lastActivitySignature)
        guard force || importantChange || now.timeIntervalSince(lastActivityUpdateAt) >= 8 else {
            return
        }

        lastActivityUpdateAt = now
        lastActivitySignature = sig
        let token = generation
        let wantedId = activityId
        // Tijdens een pauze komen er bewust geen nieuwe cijfers.
        let staleDate = activeState.pausedAt == nil ? now.addingTimeInterval(30 * 60) : nil
        let prev = operationTask

        operationTask = Task { [weak self] in
            await prev?.value
            let stillCurrent = await MainActor.run { [weak self] in
                guard let self else { return false }
                return self.generation == token && self.isActiveSession
            }
            guard stillCurrent else { return }
            let targetId = await MainActor.run { [weak self] in self?.activityId ?? wantedId }
            await Self.updateActivity(id: targetId, state: activeState, staleDate: staleDate)
        }
    }

    public func stop(areaName: String, finalState: SkiDayActivityAttributes.ContentState, date: String, durationSeconds: Int = 0) {
        generation += 1
        isActiveSession = false
        activityId = nil
        lastActivitySignature = ""

        var stoppedState = finalState
        stoppedState.isRecording = false
        stoppedState.pausedAt = nil
        stoppedState.currentSpeedKmh = 0

        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: false,
            state: stoppedState,
            durationSeconds: durationSeconds,
            forceReload: true
        )

        let prev = operationTask
        operationTask = Task {
            await prev?.value
            await Self.endAllActivities(finalState: stoppedState)
        }
    }

    /// Ruimt achtergebleven Live Activities (bijv. na een eerdere app-crash of oude versie) direct op als er geen opname loopt.
    public func cleanupOrphanedActivitiesIfIdle() {
        guard !isActiveSession else { return }
        let token = generation
        let prev = operationTask
        operationTask = Task { [weak self] in
            await prev?.value
            let stillIdle = await MainActor.run { [weak self] in
                guard let self else { return false }
                return self.generation == token && !self.isActiveSession
            }
            guard stillIdle else { return }
            await Self.endAllActivities(finalState: nil)
        }
    }

    /// Houdt de Home Screen Widget actueel wanneer dagstatistieken laden zonder lopende opname.
    public func syncIdleSnapshot(date: String, areaName: String, stats: DayStats, lastActivityLabel: String?) {
        let state = SkiDayActivityAttributes.ContentState(
            startedAt: stats.startT.map { Date(timeIntervalSince1970: $0 / 1000.0) } ?? Date(),
            isRecording: false,
            runCount: stats.runs.count,
            liftCount: stats.lifts.count,
            skiMeters: stats.skiMeters,
            totalMeters: stats.totalMeters,
            verticalMeters: Int(stats.vertical.rounded()),
            topSpeedKmh: Int((stats.effectiveTopSpeed * 3.6).rounded()),
            currentSpeedKmh: 0,
            currentAltitude: stats.points.last?.alt.map { Int($0.rounded()) },
            lastActivityLabel: lastActivityLabel
        )
        saveWidgetSnapshot(
            date: date,
            areaName: areaName,
            isRecording: false,
            state: state,
            durationSeconds: Int(stats.effectiveDurationSeconds.rounded()),
            forceReload: false
        )
    }

    // MARK: - Nonisolated ActivityKit-aanroepen (voorkomt Swift 6 data-race fouten op non-Sendable Activity)

    private nonisolated static func requestActivity(
        areaName: String,
        state: SkiDayActivityAttributes.ContentState,
        staleDate: Date?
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
        staleDate: Date?
    ) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let list = Activity<SkiDayActivityAttributes>.activities
        let target = id.flatMap { wanted in list.first(where: { $0.id == wanted }) } ?? list.first
        await target?.update(content)
    }

    private nonisolated static func endActivity(
        id: String,
        finalState: SkiDayActivityAttributes.ContentState?
    ) async {
        let content: ActivityContent<SkiDayActivityAttributes.ContentState>? = finalState.map {
            ActivityContent(state: $0, staleDate: nil)
        }
        for item in Activity<SkiDayActivityAttributes>.activities where item.id == id {
            await item.end(content, dismissalPolicy: .immediate)
        }
    }

    private nonisolated static func endAllActivities(
        finalState: SkiDayActivityAttributes.ContentState?
    ) async {
        let content: ActivityContent<SkiDayActivityAttributes.ContentState>? = finalState.map {
            ActivityContent(state: $0, staleDate: nil)
        }
        for item in Activity<SkiDayActivityAttributes>.activities {
            await item.end(content, dismissalPolicy: .immediate)
        }
    }

    // MARK: - App Group WidgetKit-snapshot

    private func saveWidgetSnapshot(
        date: String,
        areaName: String,
        isRecording: Bool,
        state: SkiDayActivityAttributes.ContentState,
        durationSeconds: Int,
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
            totalMeters: state.totalMeters,
            verticalMeters: state.verticalMeters,
            topSpeedKmh: state.topSpeedKmh,
            durationSeconds: durationSeconds,
            lastActivityLabel: state.lastActivityLabel,
            updatedAt: Date(),
            pausedAt: state.pausedAt
        )
        SkiDaySharedStore.save(snapshot)

        let now = Date()
        let sig = "\(date)|\(isRecording)|\(state.pausedAt != nil)|\(state.runCount)|\(state.liftCount)|\(Int(state.displayMeters / 100))|\(state.verticalMeters / 25)|\(state.topSpeedKmh)"
        let event = "\(date)|\(isRecording)|\(state.pausedAt != nil)|\(state.runCount)|\(state.liftCount)|\(state.displayMeters >= 1)|\(state.lastActivityLabel == SkiDayActivityAttributes.waitingForGPS)"
        if forceReload || Self.needsWidgetReload(
            event: event != lastWidgetEvent,
            change: sig != lastWidgetSignature,
            elapsed: now.timeIntervalSince(lastWidgetReloadAt),
            foreground: UIApplication.shared.applicationState == .active
        ) {
            lastWidgetSignature = sig
            lastWidgetEvent = event
            lastWidgetReloadAt = now
            WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
        }
    }

    /// iOS geeft een widget op de achtergrond zo'n 40 tot 70 verversingen per dag. Die gaan eerst naar wat de skiër
    /// wil zien: de eerste gegevens en elke nieuwe afdaling of lift. Alleen meer meters wachten vijf minuten.
    nonisolated static func needsWidgetReload(event: Bool, change: Bool, elapsed: TimeInterval, foreground: Bool) -> Bool {
        (event && elapsed >= (foreground ? 5 : 15)) || (change && elapsed >= (foreground ? 20 : 300))
    }

    private func signature(for state: SkiDayActivityAttributes.ContentState) -> String {
        "\(state.runCount)|\(state.liftCount)|\(Int(state.displayMeters / 100))|\(state.topSpeedKmh)|\(state.lastActivityLabel ?? "")|\(state.pausedAt != nil)"
    }
}
