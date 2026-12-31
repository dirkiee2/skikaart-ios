import Charts
import SwiftUI

/// De skidag in losse schermen. Je draait met de kroon door de cijfers, tijdens een opname staan de knoppen opzij.
struct SkiDayPages: View {
    private enum Side { case controls, figures }

    let day: WatchSkiDay
    let now: Date
    let connected: Bool
    let pending: Bool
    let issue: String?
    let workout: SkiWorkout
    /// Telt de afdalingen waarvoor de Watch heeft getrild.
    let finished: Int
    let send: (WatchRequest.Action) -> Void
    let confirm: (WatchRequest.Action) -> Void
    let message: (WatchSkiDay.Group) -> Void
    let stopWorkout: () -> Void
    let refresh: () -> Void

    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var side = Side.figures
    @State private var page = SkiDayPages.firstPage

    private var fresh: Bool { day.current(at: now) && connected }
    private var pages: [WatchPage] { WatchPage.visible(day, now: now) }

    private static var firstPage: WatchPage {
        #if targetEnvironment(simulator)
        if let name = UserDefaults.standard.string(forKey: "skiStorePage"), let page = WatchPage(rawValue: name) { return page }
        #endif
        return .run
    }

    var body: some View {
        ZStack {
            if day.started != nil {
                TabView(selection: $side) {
                    controls.tag(Side.controls)
                    figures.tag(Side.figures)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            } else {
                figures
            }
        }
        .onChange(of: day.started) { _, _ in
            side = .figures
            page = pages.first ?? .today
        }
        .onChange(of: finished) { _, _ in
            if side == .figures { page = .run }
        }
        .onChange(of: pages, initial: true) { _, visible in
            if !visible.contains(page) { page = visible.first ?? .today }
        }
    }

    private var figures: some View {
        TabView(selection: $page) {
            ForEach(pages, id: \.self) { page in
                screen(page).tag(page)
            }
        }
        .tabViewStyle(.verticalPage)
    }

    private func screen(_ page: WatchPage) -> some View {
        // Past een scherm niet, bijvoorbeeld met grote tekst, dan scrolt het voordat het volgende komt.
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                switch page {
                case .run: run
                case .today: today
                case .heights: heights
                case .heart: heart
                case .family: family
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("watch.page.\(page.rawValue)")
    }

    // MARK: Cijfers

    @ViewBuilder private var run: some View {
        clock
        if workout.needsAccess {
            WorkoutControls(workout: workout, day: day, stop: stopWorkout)
        }
        if let run = day.run, !run.skiing {
            overview(run)
        } else if let run = day.run {
            let skiing = run.skiing && fresh
            Text(verbatim: skiing ? "Afdaling \(run.number)" : "Laatste afdaling · \(run.number)")
                .font(.caption.weight(.semibold)).foregroundStyle(.cyan)
            Figure(value: DutchDistance.text(run.meters), label: "Afstand", tint: .cyan)
            Figure(value: meters(run.vertical), unit: "omlaag", label: "Hoogtemeters omlaag")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if skiing, !dimmed, day.recentFix(at: now), let speed = day.speedKmh {
                    Figure(value: "\(speed)", unit: "km/u", label: "Snelheid", spoken: "\(speed) kilometer per uur")
                } else {
                    Figure(value: "\(run.topSpeedKmh)", unit: "km/u top", label: "Topsnelheid", spoken: "\(run.topSpeedKmh) kilometer per uur")
                }
                WorkoutPulse(workout: workout, now: now, compact: true)
            }
        } else {
            Text("Nog geen afdaling").font(.caption.weight(.semibold)).foregroundStyle(.cyan)
            Figure(value: DutchDistance.text(day.meters), label: "Afstand", tint: .cyan)
            if let altitude = day.altitude { Figure(value: meters(altitude), unit: "hoogte", label: "Hoogte") }
            WorkoutPulse(workout: workout, now: now)
        }
    }

    /// Wat je na een afdaling wilt weten, tot de volgende begint.
    @ViewBuilder private func overview(_ run: WatchSkiDay.Run) -> some View {
        let title = [run.piste?.title ?? "Afdaling \(run.number)", run.piste?.difficulty].compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 5) {
            if let hex = run.piste?.colorHex {
                Circle().fill(Color(hex: hex)).stroke(.white.opacity(0.8), lineWidth: 1).frame(width: 11, height: 11)
            }
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Laatste afdaling: \(title)")
        .accessibilityIdentifier("watch.run.done")
        row {
            Figure(value: DutchDistance.text(run.meters), label: "Afstand", tint: .cyan, size: .title3)
            Figure(value: meters(run.vertical), unit: "omlaag", label: "Hoogtemeters omlaag", size: .title3)
        }
        row {
            Figure(value: "\(run.topSpeedKmh)", unit: "km/u top", label: "Topsnelheid", spoken: "\(run.topSpeedKmh) kilometer per uur", size: .title3)
            if let average = run.averageKmh {
                Figure(value: "\(average)", unit: "gemiddeld", label: "Gemiddelde snelheid", spoken: "\(average) kilometer per uur", size: .title3)
            }
        }
        if let start = run.start, let end = run.end, let seconds = run.seconds {
            row {
                Figure(value: SkiClock.text(seconds), unit: seconds < 3600 ? "min" : "uur", label: "Duur", size: .title3)
                if let pulse = workout.beats.average(from: start, to: end) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "heart.fill").font(.footnote).foregroundStyle(.red)
                        Figure(value: "\(pulse)", unit: "gem.", label: "Gemiddelde hartslag tijdens de afdaling", size: .title3)
                            .accessibilityIdentifier("watch.run.pulse")
                    }
                }
            }
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10, content: content)
    }

    @ViewBuilder private var today: some View {
        if day.started == nil {
            Label("Vandaag", systemImage: "figure.skiing.downhill").font(.headline).foregroundStyle(.cyan)
            if !fresh { stamp }
            idle
        } else {
            title("Vandaag")
        }
        Figure(value: DutchDistance.kilometers(day.meters) + " km", label: "Afstand", tint: .cyan)
        Figure(value: "\(day.descents)", unit: day.descents == 1 ? "afdaling" : "afdalingen", label: "Afdalingen", spoken: "\(day.descents)")
        Figure(value: meters(day.vertical), unit: "omlaag", label: "Hoogtemeters omlaag")
        if let top = day.topSpeedKmh, top > 0 {
            Figure(value: "\(top)", unit: "km/u top", label: "Topsnelheid", spoken: "\(top) kilometer per uur")
        }
        if day.started == nil {
            RefreshButton(pending: pending, action: refresh).padding(.top, 6)
        }
    }

    /// Zonder opname is er geen scherm met knoppen. Starten staat dan boven de cijfers van vandaag.
    @ViewBuilder private var idle: some View {
        VStack(spacing: 6) {
            if fresh {
                Button("Start skidag") { confirm(.start(sharing: day.sharing)) }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .disabled(pending)
            }
            WorkoutPulse(workout: workout, now: now)
            WorkoutControls(workout: workout, day: day, stop: stopWorkout)
            problem
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var heights: some View {
        title("Hoogte")
        if let heights = day.heights {
            if let altitude = (fresh ? day.altitude : nil) ?? heights.latest {
                Figure(value: meters(altitude), label: "Hoogte", tint: .cyan)
            }
            HeightChart(heights: heights)
            Text("Laatste 30 minuten").font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var heart: some View {
        title("Hartslag")
        if workout.running != nil {
            WorkoutPulse(workout: workout, now: now, id: "watch.heart.now")
            Figure(value: workout.totals.average.map(String.init) ?? "–", unit: "gemiddeld", label: "Gemiddelde hartslag")
                .accessibilityIdentifier("watch.heart.average")
            Figure(value: workout.totals.highest.map(String.init) ?? "–", unit: "hoogste", label: "Hoogste hartslag")
            Figure(value: workout.totals.kilocalories.map(String.init) ?? "–", unit: "kcal", label: "Actief verbruik", tint: .orange)
        } else {
            Text("Er loopt geen training.").font(.footnote)
            WorkoutControls(workout: workout, day: day, stop: stopWorkout)
        }
    }

    // MARK: Familie

    @ViewBuilder private var family: some View {
        VStack(alignment: .leading, spacing: 6) {
            title("Familie")
            if let meeting = day.visibleMeeting(at: now) { appointment(meeting) }
            if let group = day.visibleGroup(at: now) {
                ForEach(group.members.indices, id: \.self) { relative(group.members[$0]) }
                if group.canSend {
                    Button { message(group) } label: {
                        Label("Snelbericht", systemImage: "bubble.left.fill").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .disabled(pending)
                    if let kind = group.quick {
                        Label(kind.title, systemImage: "checkmark").font(.caption).foregroundStyle(.mint)
                    }
                }
            }
            problem
        }
    }

    @ViewBuilder private func appointment(_ meeting: WatchSkiDay.Meeting) -> some View {
        Label(meeting.time, systemImage: "person.2.fill").foregroundStyle(.mint)
        Text(meeting.name).font(.headline).privacySensitive()
        if let target = day.distanceToMeeting {
            Text(target.direction.isEmpty ? target.distance : "\(target.distance) · \(target.direction)")
                .font(.title3.bold()).foregroundStyle(.mint)
            Text("Hemelsbreed").font(.caption2).foregroundStyle(.secondary)
        }
        Text("Bijgewerkt om \(meeting.refreshed, style: .time)").font(.caption2).foregroundStyle(.secondary)
        if let id = meeting.id {
            Button(meeting.coming ? "Toezegging intrekken" : "Ik kom eraan") {
                send(.respond(meeting: id, coming: !meeting.coming))
            }
            .disabled(pending)
        }
    }

    private func relative(_ member: WatchSkiDay.Member) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(member.name).font(.body.bold())
            if let stamp = member.measured {
                if member.fresh(at: now) {
                    if let distance = member.distance {
                        Text(distance.distance).foregroundStyle(.cyan)
                    } else {
                        Text("Afstand onbekend").font(.caption)
                    }
                    Text("Om \(stamp, style: .time)").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("Oud · \(stamp, style: .time)").font(.caption).foregroundStyle(.orange)
                }
            } else {
                Text("Geen positie").font(.caption).foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
    }

    // MARK: Knoppen

    private var controls: some View {
        ScrollView {
            VStack(spacing: 8) {
                clock.frame(maxWidth: .infinity, alignment: .leading)
                if fresh, let started = day.started {
                    HStack(alignment: .top, spacing: 8) {
                        RoundButton(title: "Stop", symbol: "xmark", tint: .red) { confirm(.stop(session: started)) }
                        if day.paused == nil {
                            RoundButton(title: "Pauze", symbol: "pause.fill", tint: .orange) { confirm(.pause(session: started)) }
                        } else {
                            RoundButton(title: "Hervat", symbol: "play.fill", tint: .green) { send(.resume(session: started)) }
                        }
                    }
                    .disabled(pending)
                } else {
                    Text("Controleer de opname op je iPhone.").font(.footnote)
                }
                WorkoutControls(workout: workout, day: day, stop: stopWorkout)
                problem
                RefreshButton(pending: pending, action: refresh)
            }
            .padding(.horizontal, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("watch.page.controls")
    }

    @ViewBuilder private var problem: some View {
        if let issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
    }

    // MARK: Kopregel

    private func title(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(.headline)
            if !fresh { stamp }
        }
    }

    private var stamp: some View {
        Text("Cijfers van \(day.sent, style: .time)").font(.caption2).foregroundStyle(.orange)
    }

    private var clock: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let start = day.started {
                HStack(spacing: 5) {
                    Image(systemName: day.paused == nil ? "record.circle.fill" : "pause.circle.fill")
                        .foregroundStyle(day.paused == nil ? .red : .orange)
                        .accessibilityLabel(day.paused == nil ? "Opname loopt" : "Op pauze")
                    SkiClock.timer(from: day.clock ?? start, pausedAt: day.paused).monospacedDigit()
                    if day.paused != nil { Text("Pauze").foregroundStyle(.orange) }
                }
                .font(.headline)
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            if !fresh {
                stamp
            } else if day.paused == nil {
                if let fix = day.lastFix {
                    if now.timeIntervalSince(fix) > 60 {
                        Text("Laatste GPS om \(fix, style: .time)").font(.caption2).foregroundStyle(.orange)
                    }
                } else {
                    Text("Wacht op GPS").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
    }

    private func meters(_ value: Int) -> String { DutchDistance.number(Double(value), decimals: 0) + " m" }
}

/// Eén groot cijfer met een klein woord erachter.
private struct Figure: View {
    let value: String
    var unit = ""
    let label: String
    var tint: Color = .white
    var spoken: String?
    var size = Font.TextStyle.title2

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value).font(.system(size, design: .rounded, weight: .semibold)).monospacedDigit().foregroundStyle(tint)
            if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spoken ?? value)
    }
}

private struct HeightChart: View {
    let heights: WatchSkiDay.Heights

    var body: some View {
        let line = heights.line
        let low = line.map(\.altitude).min() ?? 0, high = line.map(\.altitude).max() ?? 0
        // Een vlak stuk hoort er vlak uit te zien.
        let room = max(20, (high - low) / 8)
        Chart(line) { sample in
            LineMark(x: .value("Tijd", sample.date), y: .value("Hoogte", sample.altitude), series: .value("Deel", sample.piece))
                .foregroundStyle(.cyan)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: heights.end.addingTimeInterval(-WatchSkiDay.Heights.step * Double(WatchSkiDay.Heights.slots))...heights.end)
        .chartYScale(domain: (low - room)...(high + room))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: low == high ? [low] : [low, high]) { mark in
                AxisGridLine()
                AxisValueLabel {
                    if let value = mark.as(Int.self) { Text(DutchDistance.number(Double(value), decimals: 0)) }
                }
            }
        }
        .frame(height: 84)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hoogte over de laatste 30 minuten")
        .accessibilityValue("Laagste \(low) meter, hoogste \(high) meter")
    }
}

private struct RoundButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                Text(title).font(.caption.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .tint(tint)
        .accessibilityLabel(title)
    }
}

struct RefreshButton: View {
    let pending: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(pending ? "Ophalen…" : "Ververs", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
        }
        .disabled(pending)
    }
}
