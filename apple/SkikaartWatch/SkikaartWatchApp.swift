import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

@main
struct SkikaartWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: SkiWatchDelegate

    var body: some Scene {
        WindowGroup {
            SkiDayFace(phone: delegate.phone, workout: delegate.workout).environment(\.locale, .dutch)
        }
    }
}

/// watchOS opent de app op de achtergrond als de iPhone een training start of een training moet worden hersteld.
@MainActor
private final class SkiWatchDelegate: NSObject, WKApplicationDelegate {
    let phone = PhoneLink()
    let workout = SkiWorkout()

    override init() {
        super.init()
        phone.exchange.onDay = { [workout] day in workout.follow(day) }
        workout.refresh = { [phone] in phone.activate() }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        workout.launched()
        phone.activate()
    }

    func handleActiveWorkoutRecovery() {
        workout.recover()
        phone.activate()
    }
}

@MainActor
private final class PhoneLink: NSObject, WCSessionDelegate {
    let exchange = WatchExchange()
    private var activating = false

    func activate() {
        guard !activating, !exchange.pending, WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate !== self { session.delegate = self }
        if session.activationState == .activated {
            send(.refresh)
        } else {
            activating = true
            session.activate()
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.activating = false
            guard WCSession.default.activationState == .activated else {
                self.exchange.offline()
                return
            }
            self.readContext()
            self.send(.refresh)
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor [weak self] in self?.readContext() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        Task { @MainActor [weak self] in self?.exchange.readContext(messageData) }
    }

    private func readContext() {
        if let data = WCSession.default.receivedApplicationContext["skiDay"] as? Data {
            exchange.readContext(data)
        }
    }

    func send(_ action: WatchRequest.Action) {
        guard !activating, !exchange.pending, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            exchange.offline()
            return
        }
        exchange.send(action) { data, handlers in
            session.sendMessageData(data, replyHandler: handlers.reply, errorHandler: handlers.failure)
        }
    }
}

private struct SkiDayFace: View {
    let phone: PhoneLink
    let workout: SkiWorkout
    @Environment(\.scenePhase) private var phase
    @State private var confirmation: WatchRequest.Action?
    @State private var now = Date()
    @State private var choosing: WatchSkiDay.Group?
    @State private var stoppingWorkout = false
    @State private var lastMeetingID: String?
    @State private var receivedFirstReply = false
    #if targetEnvironment(simulator)
    private static let sampleStart = Date().addingTimeInterval(-4560)
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let day = phone.exchange.day, Calendar.current.isDateInToday(day.sent) {
                    summary(day)
                } else {
                    Label("Skikaart", systemImage: "figure.skiing.downhill")
                        .font(.headline)
                        .foregroundStyle(.cyan)
                    Text("Open Skikaart op je iPhone. Je iPhone neemt het spoor op.")
                    WorkoutPulse(workout: workout, now: now)
                    WorkoutControls(workout: workout, day: nil) { stoppingWorkout = true }
                }
                if let issue = phone.exchange.issue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                }
                Button {
                    phone.activate()
                } label: {
                    Label(!phone.exchange.pending ? "Ververs" : "Ophalen…", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .disabled(phone.exchange.pending)
            }
            .padding(.horizontal, 4)
        }
        .onChange(of: phone.exchange.day?.sent) { _, _ in
            now = Date()
            guard phase == .active, phone.exchange.connected else { return }
            if let id = phone.exchange.day?.visibleMeeting(at: now)?.id {
                if receivedFirstReply && lastMeetingID != id {
                    WKInterfaceDevice.current().play(.notification)
                }
                lastMeetingID = id
            }
            receivedFirstReply = true
        }
        .task(id: phase) {
            guard phase == .active else { return }
            #if targetEnvironment(simulator)
            if let sample = UserDefaults.standard.string(forKey: "skiStoreSample"),
               ["skidag", "vandaag", "training"].contains(sample) {
                let active = sample != "vandaag"
                now = Date()
                let data = WatchSkiDay(sent: now, started: active ? Self.sampleStart : nil,
                                       lastFix: active ? now : nil, meters: active ? 8640 : 24500,
                                       descents: active ? 5 : 14, vertical: active ? 1460 : 3940,
                                       sharing: false, speedKmh: active ? 22 : nil, altitude: active ? 1842 : nil,
                                       workout: sample == "training")
                if let encoded = try? JSONEncoder().encode(data) {
                    _ = phone.exchange.send(.refresh) { _, handlers in handlers.reply(encoded) }
                }
                return
            }
            #endif
            phone.activate()
            while !Task.isCancelled {
                now = Date()
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                if confirmation == nil, choosing == nil, !stoppingWorkout { phone.send(.refresh) }
            }
        }
        .confirmationDialog("Snelbericht", isPresented: Binding(
            get: { choosing != nil }, set: { if !$0 { choosing = nil } }
        ), presenting: choosing) { group in
            ForEach(FamilyQuickKind.allCases, id: \.rawValue) { kind in
                Button(kind.title) { phone.send(.quick(session: group.session, kind: kind)) }
            }
            if group.quick != nil {
                Button("Bericht wissen", role: .destructive) {
                    phone.send(.quick(session: group.session, kind: nil))
                }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { _ in
            Text("Deel 30 minuten een bericht zonder locatie.")
        }
        .confirmationDialog("Training stoppen", isPresented: $stoppingWorkout) {
            Button("Stop training", role: .destructive) { workout.stopOnly() }
            Button("Annuleer", role: .cancel) {}
        } message: {
            Text("Je iPhone blijft je skidag opnemen.")
        }
        .confirmationDialog("Skidag op iPhone", isPresented: Binding(
            get: { confirmation != nil },
            set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { action in
            switch action {
            case .stop:
                Button("Stop opname", role: .destructive) { phone.send(action) }
            case .pause:
                Button("Pauzeer") { phone.send(action) }
            default:
                Button("Start opname") { phone.send(action) }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { action in
            switch action {
            case .start(true): Text("Je deelt je locatie live met je familie tijdens de opname.")
            case .start(false): Text("Je iPhone neemt op. Live delen staat uit.")
            case .pause: Text("Je iPhone neemt niets op en deelt je locatie niet, tot je hervat.")
            default: Text("De opname op je iPhone stopt. Je spoor blijft bewaard.")
            }
        }
    }

    @ViewBuilder private func summary(_ day: WatchSkiDay) -> some View {
        let fresh = day.current(at: now) && phone.exchange.connected
        if fresh, let start = day.started {
            HStack {
                Image(systemName: day.paused == nil ? "record.circle.fill" : "pause.circle.fill")
                    .foregroundStyle(day.paused == nil ? .red : .orange)
                SkiClock.timer(from: day.clock ?? start, pausedAt: day.paused).monospacedDigit()
            }.font(.headline)
            if day.paused != nil {
                Text("Op pauze").font(.caption).foregroundStyle(.orange)
            } else if let fix = day.lastFix {
                if now.timeIntervalSince(fix) > 60 {
                    Text("Laatste GPS om \(fix, style: .time)").font(.caption).foregroundStyle(.orange)
                }
            } else {
                Text("Wacht op GPS").font(.caption).foregroundStyle(.orange)
            }
        } else if fresh {
            Label("Vandaag", systemImage: "figure.skiing.downhill").foregroundStyle(.cyan)
        } else {
            Text("Laatst bijgewerkt om \(day.sent, style: .time)").font(.footnote).foregroundStyle(.orange)
        }
        Text(DutchDistance.kilometers(day.meters) + " km")
            .font(.system(.largeTitle, design: .rounded, weight: .bold))
            .monospacedDigit().foregroundStyle(.cyan)
            .lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel("Afstand")
            .accessibilityValue("\(DutchDistance.kilometers(day.meters)) kilometer")
        HStack {
            Label("\(day.descents)", systemImage: "figure.skiing.downhill")
                .accessibilityLabel("\(day.descents) afdalingen")
            Spacer()
            Label("\(day.vertical) m", systemImage: "arrow.down.right")
                .accessibilityLabel("\(day.vertical) hoogtemeters afgedaald")
        }.font(.headline).minimumScaleFactor(0.75)
        WorkoutPulse(workout: workout, now: now)
        if fresh && day.recentFix(at: now) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { liveNumbers(day) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { liveNumbers(day) }
            }
            .font(.footnote.monospacedDigit())
        }
        if fresh {
            if let started = day.started {
                if day.paused == nil {
                    Button("Pauze") { confirmation = .pause(session: started) }
                        .disabled(phone.exchange.pending)
                } else {
                    Button("Hervat") { phone.send(.resume(session: started)) }
                        .buttonStyle(.glassProminent)
                        .tint(.blue)
                        .disabled(phone.exchange.pending)
                }
                Button("Stop", role: .destructive) { confirmation = .stop(session: started) }
                    .disabled(phone.exchange.pending)
            } else {
                Button("Start skidag") { confirmation = .start(sharing: day.sharing) }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .disabled(phone.exchange.pending)
            }
            WorkoutControls(workout: workout, day: day) { stoppingWorkout = true }
            if let group = day.visibleGroup(at: now), group.canSend {
                Button {
                    choosing = group
                } label: {
                    Label("Snelbericht", systemImage: "bubble.left.fill")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .disabled(phone.exchange.pending)
                if let kind = group.quick {
                    Label(kind.title, systemImage: "checkmark").font(.caption).foregroundStyle(.mint)
                }
            }
            if let meeting = day.visibleMeeting(at: now) {
                Divider()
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
                        phone.send(.respond(meeting: id, coming: !meeting.coming))
                    }.disabled(phone.exchange.pending)
                }
            }
            if let group = day.visibleGroup(at: now), !group.members.isEmpty {
                relatives(group)
            }
        } else {
            Text("Controleer de opname op je iPhone.").font(.footnote)
            WorkoutControls(workout: workout, day: day) { stoppingWorkout = true }
        }
    }

    @ViewBuilder private func liveNumbers(_ day: WatchSkiDay) -> some View {
        if let speed = day.speedKmh {
            Text("\(speed) km/u").foregroundStyle(.cyan)
        }
        if let altitude = day.altitude {
            HStack(spacing: 4) {
                Image(systemName: "mountain.2").imageScale(.small)
                Text("\(altitude) m").lineLimit(1).minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hoogte \(altitude) meter")
        }
    }

    private func relatives(_ group: WatchSkiDay.Group) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            Label("Familie", systemImage: "person.2.fill").font(.headline)
            Text("Hemelsbreed").font(.caption2).foregroundStyle(.secondary)
            ForEach(group.members.indices, id: \.self) { index in
                let member = group.members[index]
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
            }
        }
        .privacySensitive()
    }
}
