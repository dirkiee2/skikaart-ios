import SwiftUI
import Testing
import UIKit
import WidgetKit
@testable import Skikaart

@MainActor
struct WidgetViewTests {
    private let now = Date()

    private func day(paused: Bool = false, recording: Bool = true) -> SharedSkiDaySnapshot {
        SharedSkiDaySnapshot(date: "2026-12-23", areaName: "Silvretta Arena Ischgl/Samnaun", isRecording: recording,
                             startedAt: recording ? now.addingTimeInterval(-4560) : nil, runCount: 12, liftCount: 11,
                             skiMeters: 24_500, verticalMeters: 3940, topSpeedKmh: 64, durationSeconds: 4560,
                             lastActivityLabel: "Piste 14 · Pardatschgrat", updatedAt: now, pausedAt: paused ? now : nil)
    }

    private func state(paused: Bool) -> SkiDayActivityAttributes.ContentState {
        .init(startedAt: now.addingTimeInterval(-4560), runCount: 12, liftCount: 11, skiMeters: 24_500, verticalMeters: 3940,
              topSpeedKmh: 64, currentSpeedKmh: 22, currentAltitude: 1842, lastActivityLabel: "Piste 14 · Pardatschgrat",
              pausedAt: paused ? now : nil)
    }

    @Test func yesterdayDisappearsFromTheWidget() {
        #expect(day().today(at: now) != nil)
        #expect(day().today(at: now.addingTimeInterval(86_400)) == nil)
    }

    @Test func firstDataAndRunsDoNotWaitForTheSlowInterval() {
        func due(_ event: Bool, _ change: Bool, _ elapsed: Double, _ foreground: Bool) -> Bool {
            LiveActivityManager.needsWidgetReload(event: event, change: change, elapsed: elapsed, foreground: foreground)
        }
        #expect(due(true, true, 20, false))
        #expect(!due(true, true, 5, false))
        #expect(!due(false, true, 120, false))
        #expect(due(false, true, 300, false))
        #expect(due(false, true, 20, true))
        #expect(!due(false, false, 9000, false))
    }

    /// iOS kapt een Live Activity op het toegangsscherm af boven 160 punten.
    @Test func lockScreenFitsTheSystemLimit() {
        for paused in [false, true] {
            for width in [343.0, 408.0] {
                let host = UIHostingController(rootView: LockScreenSkiDayView(areaName: "Silvretta Arena Ischgl/Samnaun", state: state(paused: paused)))
                let size = host.sizeThatFits(in: CGSize(width: width, height: 1000))
                #expect(size.height <= 160, "\(size.height) bij \(width)")
            }
        }
    }

    @Test func rendersEveryFamily() throws {
        let sheet = VStack(alignment: .leading, spacing: 14) {
            homeScreen(.light)
            homeScreen(.dark)
            lockScreenWidgets
            liveActivity(paused: false)
            liveActivity(paused: true)
        }
        .padding(16)
        .frame(width: 740)
        .background(Color(white: 0.6))
        .environment(\.locale, .dutch)

        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size.width == 740)
        Attachment.record(try #require(image.pngData()), named: "skikaart-widgets.png")
    }

    private func homeScreen(_ scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                tile(.systemSmall, day(), 158, 158)
                tile(.systemSmall, day(paused: true), 158, 158)
                tile(.systemSmall, day(recording: false), 158, 158)
                tile(.systemSmall, nil, 158, 158)
            }
            HStack(spacing: 10) {
                tile(.systemMedium, day(), 338, 158)
                tile(.systemMedium, day(paused: true), 338, 158)
            }
        }
        .padding(10)
        .background(scheme == .dark ? Color.black : Color(white: 0.88))
        .environment(\.colorScheme, scheme)
    }

    private var lockScreenWidgets: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                accessory(.accessoryCircular, day(), 58, 58)
                accessory(.accessoryRectangular, day(), 150, 58)
                accessory(.accessoryCircular, day(paused: true), 58, 58)
                accessory(.accessoryRectangular, day(paused: true), 150, 58)
                accessory(.accessoryCircular, nil, 58, 58)
                accessory(.accessoryRectangular, nil, 150, 58)
            }
            HStack(spacing: 10) {
                accessory(.accessoryInline, day(), 220, 24)
                accessory(.accessoryInline, nil, 220, 24)
            }
        }
    }

    private func liveActivity(paused: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            LockScreenSkiDayView(areaName: "Silvretta Arena Ischgl/Samnaun", state: state(paused: paused))
                .frame(width: 370)
                .background(Color(red: 0.06, green: 0.10, blue: 0.16), in: .rect(cornerRadius: 24))
            SmartStackSkiDayView(state: state(paused: paused))
                .frame(width: 170, height: 76)
                .background(Color.black, in: .rect(cornerRadius: 18))
        }
    }

    private func tile(_ family: WidgetFamily, _ day: SharedSkiDaySnapshot?, _ width: CGFloat, _ height: CGFloat) -> some View {
        SkiDayWidgetContent(family: family, day: day)
            .padding(16)
            .frame(width: width, height: height, alignment: .topLeading)
            .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 22))
    }

    private func accessory(_ family: WidgetFamily, _ day: SharedSkiDaySnapshot?, _ width: CGFloat, _ height: CGFloat) -> some View {
        SkiDayWidgetContent(family: family, day: day)
            .frame(width: width, height: height)
            .foregroundStyle(.white)
            .background(Color(white: 0.25))
    }
}
