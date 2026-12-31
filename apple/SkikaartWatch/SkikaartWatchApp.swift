import HealthKit
import OSLog
import SwiftUI
import WatchConnectivity
import WatchKit

@main
struct SkikaartWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: SkiWatchDelegate

    var body: some Scene {
        WindowGroup {
            SkiDayFace(phone: delegate.phone, workout: delegate.workout, finish: delegate.finish).environment(\.locale, .dutch)
        }
    }
}

/// watchOS opent de app op de achtergrond als de iPhone een training start of een training moet worden hersteld.
@MainActor
private final class SkiWatchDelegate: NSObject, WKApplicationDelegate {
    let phone = PhoneLink()
    let workout = SkiWorkout()
    let finish = RunFinish()

    override init() {
        super.init()
        phone.exchange.onDay = { [workout, finish] day in
            workout.follow(day)
            finish.follow(day)
        }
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

/// Trilt na elke afdaling. Met de pols omlaag staat watchOS dat alleen toe tijdens een training.
@MainActor @Observable
final class RunFinish {
    private(set) var count = 0
    @ObservationIgnored private var signal = RunSignal()
    @ObservationIgnored private let log = Logger(subsystem: "nl.skikaart.app", category: "training")

    func follow(_ day: WatchSkiDay) {
        guard signal.rings(day, now: Date()) else { return }
        count += 1
        log.notice("Afdaling klaar, trilling")
        WKInterfaceDevice.current().play(.success)
    }
}

@MainActor
final class PhoneLink: NSObject, WCSessionDelegate {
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
    let finish: RunFinish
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

    private var waiting: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Label("Skikaart", systemImage: "figure.skiing.downhill")
                    .font(.headline)
                    .foregroundStyle(.cyan)
                Text("Open Skikaart op je iPhone. Je iPhone neemt het spoor op.")
                WorkoutPulse(workout: workout, now: now)
                WorkoutControls(workout: workout, day: nil) { stoppingWorkout = true }
                if let issue = phone.exchange.issue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                }
                RefreshButton(pending: phone.exchange.pending, action: phone.activate)
            }
            .padding(.horizontal, 4)
        }
    }

    var body: some View {
        ZStack {
            if let day = phone.exchange.day, Calendar.current.isDateInToday(day.sent) {
                SkiDayPages(day: day, now: now, connected: phone.exchange.connected, pending: phone.exchange.pending,
                            issue: phone.exchange.issue, workout: workout, finished: finish.count, send: phone.send,
                            confirm: { confirmation = $0 }, message: { choosing = $0 },
                            stopWorkout: { stoppingWorkout = true }, refresh: phone.activate)
            } else {
                waiting
            }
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
            // Met de pols omlaag blijven de cijfers staan zolang er een training loopt. Vraag ze dan minder vaak op.
            let dimmed = phase == .inactive && workout.running != nil
            guard phase == .active || dimmed else { return }
            #if targetEnvironment(simulator)
            if let sample = UserDefaults.standard.string(forKey: "skiStoreSample"),
               ["skidag", "vandaag", "training", "pauze", "afdaling"].contains(sample) {
                // Blijf sturen, anders gelden de cijfers na een minuut als oud.
                while !Task.isCancelled {
                    now = Date()
                    if let encoded = try? JSONEncoder().encode(WatchSkiDay.sample(sample, start: Self.sampleStart, now: now)) {
                        _ = phone.exchange.send(.refresh) { _, handlers in handlers.reply(encoded) }
                    }
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                }
                return
            }
            #endif
            phone.activate()
            while !Task.isCancelled {
                now = Date()
                do { try await Task.sleep(for: .seconds(dimmed ? 30 : 10)) } catch { return }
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
}

#if targetEnvironment(simulator)
private extension WatchSkiDay {
    /// Verzonnen skidag voor schermafdrukken en tests in de simulator.
    static func sample(_ kind: String, start: Date, now: Date) -> WatchSkiDay {
        let active = kind != "vandaag"
        var day = WatchSkiDay(sent: now, started: active ? start : nil, lastFix: active ? now : nil,
                              meters: active ? 8640 : 24500, descents: active ? 5 : 14, vertical: active ? 1460 : 3940,
                              sharing: false, speedKmh: active ? 46 : nil, altitude: active ? 1842 : nil,
                              workout: ["training", "afdaling"].contains(kind), topSpeedKmh: active ? 61 : 68)
        guard active else { return day }
        day.run = Run(number: 5, meters: 2140, vertical: 412, topSpeedKmh: 58, skiing: true)
        // Twee keer omhoog met de lift en naar beneden, met een korte pauze ertussen.
        let shape = [2010, 2060, 2110, 2160, 2210, 2260, 2310, 2360, 2400, 2370, 2300, 2230, 2150, 2080, 2020]
        day.heights = Heights(end: now, values: (0..<Heights.slots).map { $0 == 44 ? 1842 : $0 == 15 ? nil : shape[$0 % shape.count] })
        if kind == "pauze" {
            day.paused = start.addingTimeInterval(4200)
        }
        // Bij "afdaling" is de skiër een minuut na het openen beneden.
        let end = kind == "afdaling" ? start.addingTimeInterval(4620) : now.addingTimeInterval(-360)
        if kind == "pauze" || kind == "afdaling" && now >= end {
            day.run = Run(number: 5, meters: 2140, vertical: 412, topSpeedKmh: 58, skiing: false,
                          start: end.addingTimeInterval(-252), end: end,
                          piste: .init(title: "Piste 26", difficulty: "rood", colorHex: "#d32f2f"))
        }
        guard kind == "training" else { return day }
        day.group = Group(session: UUID(uuidString: "7F3C7B1E-0000-4000-8000-000000000001")!, refreshed: now,
                          members: [Member(name: "Lisa", measured: now, distance: Relative(meters: 640, direction: "NO")),
                                    Member(name: "Tom", measured: nil, distance: nil)],
                          quick: nil, canSend: true)
        day.meeting = Meeting(id: "proef", name: "Filzsteinalm", time: "12:30", coming: false, refreshed: now)
        day.distanceToMeeting = Relative(meters: 1200, direction: "ZW")
        return day
    }
}
#endif
