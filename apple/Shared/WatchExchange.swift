import Foundation
import Observation

/// WCSession roept deze twee blokken vanaf een achtergrondthread aan. Maak ze
/// buiten de MainActor en geef alleen het eerste resultaat door aan SwiftUI.
struct WatchResponseHandlers: Sendable {
    let reply: @Sendable (Data) -> Void
    let failure: @Sendable (any Error) -> Void

    nonisolated init(_ channel: AsyncStream<Data>.Continuation) {
        reply = { @Sendable data in
            channel.yield(data)
            channel.finish()
        }
        failure = { @Sendable _ in channel.finish() }
    }
}

@MainActor @Observable
final class WatchExchange {
    private(set) var day: WatchSkiDay?
    private var lastDirectReply = Date.distantPast
    private(set) var pending = false
    private(set) var issue: String?
    private(set) var connected = false
    /// Loopt ook door als het scherm uit is en SwiftUI niets bijwerkt.
    @ObservationIgnored var onDay: ((WatchSkiDay) -> Void)?

    func readContext(_ data: Data) {
        guard var snapshot = try? JSONDecoder().decode(WatchSkiDay.self, from: data),
              snapshot.sent > (day?.sent ?? .distantPast) else { return }
        let now = Date()
        snapshot = snapshot.contextOnly
        // Een nieuwe opname-update mag de geldigheid van een ouder direct antwoord niet verlengen.
        if (-5...60).contains(now.timeIntervalSince(lastDirectReply)) {
            snapshot.meeting = day?.visibleMeeting(at: now)
            snapshot.group = day?.visibleGroup(at: now)
            if snapshot.meeting != nil { snapshot.distanceToMeeting = day?.distanceToMeeting }
        }
        day = snapshot
        onDay?(snapshot)
    }

    func offline() {
        connected = false
        issue = "Geen verbinding. Open Skikaart op je iPhone en probeer opnieuw."
    }

    /// Iedere poging heeft een eigen kanaal. Een antwoord na de deadline kan
    /// daardoor geen nieuw verzoek afmaken of de nieuwere cijfers overschrijven.
    @discardableResult
    func send(_ action: WatchRequest.Action, timeout: Duration = .seconds(15),
              transport: (Data, WatchResponseHandlers) -> Void) -> Task<Void, Never>? {
        guard !pending else { return nil }
        let request = WatchRequest(sent: Date(), action: action)
        guard let data = try? JSONEncoder().encode(request) else { return nil }
        pending = true
        let (replies, channel) = AsyncStream<Data>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let deadline = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            channel.finish()
        }
        transport(data, WatchResponseHandlers(channel))
        return Task { @MainActor [weak self] in
            defer { deadline.cancel() }
            var iterator = replies.makeAsyncIterator()
            let reply = await iterator.next()
            guard let self else { return }
            self.pending = false
            guard let reply, let snapshot = try? JSONDecoder().decode(WatchSkiDay.self, from: reply) else {
                self.connected = false
                self.issue = action == .refresh
                    ? "Verversen mislukt. Controleer je iPhone."
                    : "Geen bevestiging. Controleer je iPhone."
                return
            }
            self.connected = true
            if snapshot.sent >= (self.day?.sent ?? .distantPast) {
                self.lastDirectReply = snapshot.sent
                self.day = snapshot
                self.onDay?(snapshot)
            }
            self.issue = snapshot.message
        }
    }
}
