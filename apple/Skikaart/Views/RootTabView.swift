import SwiftUI
import UIKit

/// Hoofdschil van Skikaart op iOS 26: zwevende Liquid Glass-tabbalk, aparte Zoeken-tab en live opname-accessory.
struct RootTabView: View {
    @State private var model = AppModel()
    @State private var handledIncomingFileId: UUID?
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    let launchTarget: String?
    let incomingTrackFile: IncomingTrackFile?

    var body: some View {
        TabView(selection: $model.selectedTab) {
            Tab("Kaart", systemImage: "map.fill", value: AppTab.map) {
                MapScreen(model: model)
            }

            Tab("Skidag", systemImage: "figure.skiing.downhill", value: AppTab.track) {
                NavigationStack(path: $model.trackNavigationPath) {
                    TrackView(model: model)
                        .navigationDestination(for: String.self) { date in
                            SkiDayDetailView(model: model, date: date)
                        }
                }
            }

            Tab("Familie", systemImage: "person.2.fill", value: AppTab.family) {
                NavigationStack {
                    FamilyView(model: model, initialInviteCode: model.family.pendingInviteCode)
                }
            }
            .badge(model.family.activeMapMemberCount)

            Tab("Bewaard", systemImage: "star.fill", value: AppTab.saved) {
                NavigationStack {
                    SavedView(model: model)
                }
            }

            Tab("Zoeken", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                NavigationStack {
                    SearchTabView(model: model)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(LiveTrackAccessoryModifier(model: model))
        .preferredColorScheme(model.appearanceMode.preferredColorScheme)
        .fullScreenCover(item: $model.activeMap3D) { presentation in
            Map3DView(presentation: presentation)
        }
        .task {
            await model.bootstrap(initialTarget: launchTarget, isDark: systemColorScheme == .dark)
            if let file = incomingTrackFile, handledIncomingFileId != file.id {
                handledIncomingFileId = file.id
                await model.importTrackFiles([file.url], openTrackTab: true)
            }
        }
        .onChange(of: systemColorScheme) { _, newScheme in
            model.setSystemDarkMode(newScheme == .dark)
        }
        .onChange(of: model.selectedTab) { _, newTab in
            model.handleTabChanged(to: newTab)
        }
        .onChange(of: launchTarget) { _, newTarget in
            guard let newTarget, !newTarget.isEmpty else { return }
            Task {
                await model.handleDeepLink(newTarget)
            }
        }
        .onChange(of: incomingTrackFile) { _, newFile in
            guard let newFile, handledIncomingFileId != newFile.id else { return }
            handledIncomingFileId = newFile.id
            Task {
                await model.importTrackFiles([newFile.url], openTrackTab: true)
            }
        }
        .onChange(of: model.family.familyGeoJSON) { _, _ in
            model.syncFamilyOverlay()
        }
        .task {
            // De app staat open terwijl de dag wisselt.
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
                await model.refreshDay()
            }
        }
        .onChange(of: scenePhase) { previous, phase in
            let active = (phase == .active)
            model.family.setSceneActive(active)
            model.track.setForeground(active)
            // Zolang de app nog zichtbaar is, telt het verversen van de widget niet mee voor het dagbudget van iOS.
            if previous == .active { model.refreshLiveSurfaces() }
            if active && model.track.isRecording {
                model.syncTrackOverlay()
                model.scheduleTrackMatching()
            }
            if active {
                if !model.track.isRecording {
                    model.liveActivity.cleanupOrphanedActivitiesIfIdle()
                    Task { await model.refreshDay() }
                }
            }
        }
    }
}

/// Plaatst de zwevende live opnamebalk direct boven de tabbalk zodra "Mijn skidag" actief is (iOS 26.1+).
private struct LiveTrackAccessoryModifier: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: model.track.isRecording && model.selectedTab != .track) {
                LiveTrackAccessoryBar(model: model)
            }
        } else {
            content
        }
    }
}

/// Zwevende live opnamebalk boven de Liquid Glass-tabbalk.
/// Let op: de balk zelf is al glas, dus alle knoppen erin gebruiken plain-stijl (nooit `.buttonStyle(.glass)`).
private struct LiveTrackAccessoryBar: View {
    let model: AppModel
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var stats: DayStats { model.track.liveStats }

    private var startDate: Date {
        model.track.clockStart
            ?? stats.startT.map { Date(timeIntervalSince1970: $0 / 1000.0) }
            ?? Date()
    }

    private var clock: Text { SkiClock.timer(from: startDate, pausedAt: model.track.pausedAt) }

    private var status: String {
        if model.track.isPaused { return "Op pauze" }
        return model.track.latestFix == nil ? "Wacht op GPS" : "Skidag actief"
    }

    private var statsSummary: String {
        if stats.hasSkiActivity {
            let runs = stats.runs.count
            let dist = TrackAnalyzer.formatDistance(stats.effectiveMeters)
            let vert = Int(stats.vertical.rounded())
            return "\(runs) afd. · \(dist) · \(vert) m ↓"
        }
        let dist = TrackAnalyzer.formatDistance(stats.totalMeters)
        let cur = TrackAnalyzer.formatKmh(stats.currentSpeed)
        let top = TrackAnalyzer.formatKmh(stats.effectiveTopSpeed)
        if stats.currentSpeed >= 0.4 && !model.track.isPaused {
            return "\(dist) · \(cur) · max \(top)"
        }
        return "\(dist) · max \(top)"
    }

    private var inlineMetricText: String {
        if stats.vertical > 0 {
            return "· \(Int(stats.vertical.rounded())) m ↓"
        }
        return "· \(TrackAnalyzer.formatDistance(stats.totalMeters))"
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                model.openTrack()
            } label: {
                HStack(spacing: 8) {
                    if model.track.isPaused {
                        Image(systemName: "pause.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(SkikaartColor.warn)
                    } else {
                        Circle()
                            .fill(SkikaartColor.danger)
                            .frame(width: 9, height: 9)
                            .opacity(reduceMotion ? 1.0 : (pulse ? 0.35 : 1.0))
                    }

                    if placement == .inline {
                        HStack(spacing: 6) {
                            clock
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text(inlineMetricText)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(status)
                                    .font(.subheadline.weight(.semibold))
                                clock
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(model.track.isPaused ? SkikaartColor.warn : SkikaartColor.danger)
                                    .monospacedDigit()
                            }
                            Text(statsSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(status), \(statsSummary). Tik om te openen.")
            .accessibilityIdentifier("accessory.trackOpenButton")

            // In de smalle balk naast de tabs is te weinig ruimte. Tik daar op de balk om te pauzeren.
            if placement != .inline {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if model.track.isPaused { model.resumeSkiDay() } else { model.pauseSkiDay() }
                } label: {
                    Image(systemName: model.track.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.track.isPaused ? "Hervat skidag" : "Pauzeer skidag")
                .accessibilityIdentifier("accessory.trackPauseButton")
            }

            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                model.stopSkiDay()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(SkikaartColor.danger)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .labelStyle(.iconOnly)
            .accessibilityLabel("Stop skidag-opname")
            .accessibilityIdentifier("accessory.trackStopButton")
        }
        .padding(.horizontal, 14)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
