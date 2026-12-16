import UIKit
import Foundation
import WatchConnectivity

/// WCSession levert zijn antwoordblok op een seriële achtergrondwachtrij. Het blok
/// gaat eenmalig naar de hoofdactor en wordt uitsluitend daar aangeroepen.
private final class WatchReply: @unchecked Sendable {
    let send: (Data) -> Void
    init(_ send: @escaping (Data) -> Void) { self.send = send }
}

@MainActor
final class WatchLink: NSObject, WCSessionDelegate {
    private weak var app: AppModel?
    private var lastSent: Date?

    func connect(to model: AppModel) {
        guard WCSession.isSupported() else { return }
        app = model
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func publish(force: Bool = false) {
        guard let app, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        if !force, let lastSent, Date().timeIntervalSince(lastSent) < 30 { return }
        var snapshot = app.watchDay()
        // Alleen dagcijfers in de systeemcache. Een afspraak gaat uitsluitend via een rechtstreeks antwoord.
        snapshot.meeting = nil
        do {
            try session.updateApplicationContext(["skiDay": try JSONEncoder().encode(snapshot)])
            lastSent = snapshot.sent
        } catch { lastSent = nil }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor [weak self] in self?.publish(force: true) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.publish(force: true) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        let reply = WatchReply(replyHandler)
        Task { @MainActor [weak self] in
            guard let app = self?.app, let request = try? JSONDecoder().decode(WatchRequest.self, from: data) else {
                reply.send(Data())
                return
            }
            let response = await app.handleWatchRequest(request)
            reply.send((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}

extension AppModel {
    func watchDay(message: String? = nil) -> WatchSkiDay {
        let stats = track.liveStats
        var appointment: WatchSkiDay.Meeting?
        if let state = family.state, let meet = state.meet, meet.isToday, family.creds?.memberId == state.you,
           let refreshed = family.lastRefresh, !family.isLeaving {
            appointment = .init(id: meet.meetingId, name: String(meet.name.prefix(70)), time: meet.time,
                                coming: meet.coming?.contains(state.you) ?? false, refreshed: refreshed)
        }
        let today = stats.endT.map { Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0 / 1000)) } ?? false
        return WatchSkiDay(sent: Date(), started: track.startedAt, lastFix: track.latestFix,
                           meters: today ? stats.effectiveMeters : 0, descents: today ? stats.runs.count : 0,
                           vertical: today ? Int(stats.vertical.rounded()) : 0, sharing: family.shareLocation,
                           meeting: appointment, message: message)
    }

    func handleWatchRequest(_ request: WatchRequest) async -> WatchSkiDay {
        guard request.matches(watchDay(), now: Date()) else {
            return watchDay(message: "De situatie is gewijzigd. Controleer en probeer opnieuw.")
        }
        switch request.action {
        case .refresh:
            if family.creds != nil, (family.lastRefresh?.timeIntervalSinceNow ?? -1000) < -45, !family.isLoading {
                await family.refresh()
            }
        case .start:
            guard UIApplication.shared.applicationState == .active, track.foreground, !track.isStarting, track.interruptedSession == nil else {
                return watchDay(message: "Open Skikaart op je iPhone om te starten of te hervatten.")
            }
            guard track.canRecord, await startSkiDay(askNotifications: false) == .started else {
                return watchDay(message: "Controleer je iPhone en geef locatietoegang om te starten.")
            }
        case .stop:
            stopSkiDay()
        case let .respond(id, coming):
            guard !family.updatingGroup else { return watchDay(message: "Probeer het over een paar seconden opnieuw.") }
            await family.perform(.respond(id, coming))
            let meeting = watchDay().meeting
            guard family.actionError == nil, meeting?.id == id, meeting?.coming == coming else {
                return watchDay(message: "Reactie niet bevestigd. Controleer Familie op je iPhone.")
            }
        }
        return watchDay()
    }
}
