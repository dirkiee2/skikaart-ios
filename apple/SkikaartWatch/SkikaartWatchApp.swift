import SwiftUI
import WatchConnectivity

@main
struct SkikaartWatchApp: App {
    @State private var phone = PhoneLink()

    var body: some Scene {
        WindowGroup { SkiDayFace(phone: phone) }
    }
}

@MainActor @Observable
private final class PhoneLink: NSObject, WCSessionDelegate {
    private(set) var day: WatchSkiDay?
    private(set) var pending: UUID?
    private(set) var issue: String?
    private(set) var connected = false

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState == .activated {
            send(.refresh)
        } else {
            session.delegate = self
            session.activate()
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor [weak self] in
            self?.readContext()
            self?.send(.refresh)
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor [weak self] in self?.readContext() }
    }

    private func readContext() {
        guard let data = WCSession.default.receivedApplicationContext["skiDay"] as? Data,
              var snapshot = try? JSONDecoder().decode(WatchSkiDay.self, from: data),
              snapshot.sent > (day?.sent ?? .distantPast) else { return }
        snapshot.meeting = day?.visibleMeeting(at: Date())
        day = snapshot
    }

    func send(_ action: WatchRequest.Action) {
        guard pending == nil, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            connected = false
            return
        }
        let request = WatchRequest(sent: Date(), action: action)
        guard let data = try? JSONEncoder().encode(request) else { return }
        let id = UUID()
        pending = id
        if action != .refresh { issue = nil }
        session.sendMessageData(data, replyHandler: { [weak self] reply in
            Task { @MainActor in self?.finish(id, reply: reply) }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.finish(id, reply: nil) }
        })
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            self?.finish(id, reply: nil)
        }
    }

    private func finish(_ id: UUID, reply: Data?) {
        guard pending == id else { return }
        pending = nil
        guard let reply, let snapshot = try? JSONDecoder().decode(WatchSkiDay.self, from: reply) else {
            connected = false
            issue = "Geen bevestiging. Controleer je iPhone."
            return
        }
        connected = true
        if snapshot.sent >= (day?.sent ?? .distantPast) { day = snapshot }
        if let message = snapshot.message { issue = message }
        else if issue == "Geen bevestiging. Controleer je iPhone." { issue = nil }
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
                if let day = phone.day, Calendar.current.isDateInToday(day.sent) {
                    summary(day)
                } else {
                    Label("Skikaart", systemImage: "figure.skiing.downhill")
                        .font(.headline)
                        .foregroundStyle(.cyan)
                    Text("Open Skikaart op je iPhone. Je iPhone neemt het spoor op.")
                }
                if let issue = phone.issue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                }
                Button {
                    phone.activate()
                } label: {
                    Label(phone.pending == nil ? "Ververs" : "Ophalen…", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .disabled(phone.pending != nil)
            }
            .padding(.horizontal, 4)
        }
        .onChange(of: phone.day?.sent) { _, _ in now = Date() }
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
        let fresh = day.current(at: now) && phone.connected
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
                    .disabled(phone.pending != nil)
            } else {
                Button("Start skidag") { confirmation = .start(sharing: day.sharing) }
                    .buttonStyle(.glassProminent)
                    .tint(.blue)
                    .disabled(phone.pending != nil)
            }
            if let meeting = day.visibleMeeting(at: now) {
                Divider()
                Label(meeting.time, systemImage: "person.2.fill").foregroundStyle(.mint)
                Text(meeting.name).font(.headline).privacySensitive()
                Text("Bijgewerkt om \(meeting.refreshed, style: .time)").font(.caption2).foregroundStyle(.secondary)
                if let id = meeting.id {
                    Button(meeting.coming ? "Toezegging intrekken" : "Ik kom eraan") {
                        phone.send(.respond(meeting: id, coming: !meeting.coming))
                    }.disabled(phone.pending != nil)
                }
            }
        } else {
            Text("Controleer de opname op je iPhone.").font(.footnote)
        }
    }
}
