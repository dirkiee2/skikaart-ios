import SwiftUI
import WatchConnectivity

@main
struct SkikaartWatchApp: App {
    @State private var phone = PhoneLink()

    var body: some Scene {
        WindowGroup { SkiDayFace(phone: phone) }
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
    @Environment(\.scenePhase) private var phase
    @State private var confirmation: WatchRequest.Action?
    @State private var now = Date()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                if let day = phone.exchange.day, Calendar.current.isDateInToday(day.sent) {
                    summary(day)
                } else {
                    Label("Skikaart", systemImage: "figure.skiing.downhill")
                        .font(.headline)
                        .foregroundStyle(.cyan)
                    Text("Open Skikaart op je iPhone. Je iPhone neemt het spoor op.")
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
        .onChange(of: phone.exchange.day?.sent) { _, _ in now = Date() }
        .task(id: phase) {
            guard phase == .active else { return }
            phone.activate()
            while !Task.isCancelled {
                now = Date()
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                if confirmation == nil { phone.send(.refresh) }
            }
        }
        .confirmationDialog("Skidag op iPhone", isPresented: Binding(
            get: { confirmation != nil },
            set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { action in
            switch action {
            case .stop:
                Button("Stop opname", role: .destructive) { phone.send(action) }
            default:
                Button("Start opname") { phone.send(action) }
            }
            Button("Annuleer", role: .cancel) {}
        } message: { action in
            switch action {
            case .start(true): Text("Je deelt je locatie live met je familie tijdens de opname.")
            case .start(false): Text("Je iPhone neemt op. Live delen staat uit.")
            default: Text("De opname op je iPhone stopt. Je spoor blijft bewaard.")
            }
        }
    }

    @ViewBuilder private func summary(_ day: WatchSkiDay) -> some View {
        let fresh = day.current(at: now) && phone.exchange.connected
        if fresh, let start = day.started {
            HStack {
                Image(systemName: "record.circle.fill").foregroundStyle(.red)
                Text(start, style: .timer).monospacedDigit()
            }.font(.headline)
            if let fix = day.lastFix {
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
        Text((day.meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km")
            .font(.system(.largeTitle, design: .rounded, weight: .bold))
            .monospacedDigit().foregroundStyle(.cyan)
            .lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel("Afstand")
            .accessibilityValue("\((day.meters / 1000).formatted(.number.precision(.fractionLength(1)))) kilometer")
        HStack {
            Label("\(day.descents)", systemImage: "figure.skiing.downhill")
                .accessibilityLabel("\(day.descents) afdalingen")
            Spacer()
            Label("\(day.vertical) m", systemImage: "arrow.down.right")
                .accessibilityLabel("\(day.vertical) hoogtemeters afgedaald")
        }.font(.headline).minimumScaleFactor(0.75)
        if fresh {
            if let started = day.started {
                Button("Stop", role: .destructive) { confirmation = .stop(session: started) }
                    .disabled(phone.exchange.pending)
            } else {
                Button("Start skidag") { confirmation = .start(sharing: day.sharing) }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .disabled(phone.exchange.pending)
            }
            if let meeting = day.visibleMeeting(at: now) {
                Divider()
                Label(meeting.time, systemImage: "person.2.fill").foregroundStyle(.mint)
                Text(meeting.name).font(.headline).privacySensitive()
                Text("Bijgewerkt om \(meeting.refreshed, style: .time)").font(.caption2).foregroundStyle(.secondary)
                if let id = meeting.id {
                    Button(meeting.coming ? "Toezegging intrekken" : "Ik kom eraan") {
                        phone.send(.respond(meeting: id, coming: !meeting.coming))
                    }.disabled(phone.exchange.pending)
                }
            }
        } else {
            Text("Controleer de opname op je iPhone.").font(.footnote)
        }
    }
}
