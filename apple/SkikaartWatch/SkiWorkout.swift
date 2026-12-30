import Foundation
import HealthKit
import Observation
import OSLog

/// Houdt een skitraining bij zolang de iPhone een skidag opneemt. De Watch meet dan vaak de hartslag,
/// ook met het scherm uit. De iPhone bepaalt start, pauze en stop.
@MainActor @Observable
final class SkiWorkout: NSObject {
    private(set) var running: SkiWorkoutPlan.Running?
    private(set) var saving = false
    private(set) var needsAccess = false
    private(set) var notice: String?
    private(set) var pulse: Int?
    private(set) var pulseAt: Date?
    private(set) var totals = Totals()

    /// Cijfers over de hele training tot nu toe.
    struct Totals: Equatable, Sendable {
        var average: Int?
        var highest: Int?
        var kilocalories: Int?
    }

    /// Vraagt de iPhone om de actuele stand, zodat een gemist stopbericht niet lang blijft hangen.
    @ObservationIgnored var refresh: (() -> Void)?
    @ObservationIgnored private var lastRefresh = Date()
    @ObservationIgnored private var lastDay: WatchSkiDay?
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var closing = false
    @ObservationIgnored private var reason: String?
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var asking = false
    @ObservationIgnored private var heardPulse = false
    private nonisolated static let log = Logger(subsystem: "nl.skikaart.app", category: "PROEF")
    private static let early = UserDefaults.standard.bool(forKey: "skiRace")

    private static let sessionKey = "skiWorkoutSession"
    private static let skippedKey = "skiWorkoutSkipped"
    private static let denied = "Skikaart mag geen trainingen bewaren. Zet Trainingen aan bij Skikaart in de Gezondheid-app op je iPhone."

    /// De skidag waarvoor je de training zelf hebt gestopt. Die start niet vanzelf opnieuw.
    private var skipped: Date? {
        get { UserDefaults.standard.object(forKey: Self.skippedKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: Self.skippedKey) }
    }

    func follow(_ day: WatchSkiDay) {
        lastDay = day
        guard !saving else { return }
        apply(SkiWorkoutPlan.next(day: day, running: running, skipped: skipped, now: Date()))
    }

    private func apply(_ step: SkiWorkoutPlan.Step) {
        switch step {
        case .none: break
        case let .start(id): begin(id)
        case let .bind(id):
            running?.session = id
            UserDefaults.standard.set(id, forKey: Self.sessionKey)
            if let lastDay { follow(lastDay) }
        case .pause:
            running?.paused = true
            session?.pause()
        case .resume:
            running?.paused = false
            session?.resume()
        case .finish: finish()
        }
    }

    /// De iPhone heeft de Watch-app geopend om te trainen.
    func launched() { begin(nil) }

    func startNow() {
        guard let day = lastDay, day.workout == true, let started = day.started, day.paused == nil else { return }
        skipped = nil
        begin(started)
    }

    func stopOnly() {
        skipped = running?.session ?? lastDay?.started
        finish()
    }

    func askAccess() async {
        asking = true
        Self.log.notice("PROEF verzoek begint vroeg=\(Self.early)")
        let poll = Task { [store] in
            while !Task.isCancelled {
                if store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized {
                    Self.log.notice("PROEF status is toegestaan, verzoek loopt=\(self.asking)")
                    if Self.early, let started = self.lastDay?.started { self.begin(started, "poll") }
                    return
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        defer { poll.cancel() }
        try? await store.requestAuthorization(
            toShare: [HKObjectType.workoutType()],
            read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        )
        asking = false
        Self.log.notice("PROEF verzoek klaar")
        startNow()
    }

    func recover() {
        store.recoverActiveWorkoutSession { @Sendable [weak self] found, _ in
            nonisolated(unsafe) let found = found
            Task { @MainActor in self?.adopt(found) }
        }
    }

    private func adopt(_ found: HKWorkoutSession?) {
        guard let found, running == nil else { return }
        attach(found)
        running = .init(session: UserDefaults.standard.object(forKey: Self.sessionKey) as? Date,
                        began: found.startDate ?? Date(), paused: found.state == .paused)
        if let lastDay { follow(lastDay) }
    }

    private func begin(_ id: Date?, _ source: String = "gewoon") {
        guard running == nil, !saving, HKHealthStore.isHealthDataAvailable() else { return }
        if asking, !Self.early {
            Self.log.notice("PROEF start uitgesteld, verzoek loopt nog")
            return
        }
        let access = store.authorizationStatus(for: HKObjectType.workoutType())
        needsAccess = access == .notDetermined
        guard access == .sharingAuthorized else {
            notice = needsAccess ? nil : Self.denied
            return
        }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor
        do {
            let now = Date()
            attach(try HKWorkoutSession(healthStore: store, configuration: configuration))
            Self.log.notice("PROEF training start bron=\(source) verzoek loopt=\(self.asking)")
            running = .init(session: id, began: now)
            notice = nil
            lastRefresh = now
            UserDefaults.standard.set(id, forKey: Self.sessionKey)
            session?.startActivity(with: now)
            builder?.beginCollection(withStart: now) { @Sendable [weak self] started, _ in
                guard !started else { return }
                Task { @MainActor in self?.interrupted("De training kon niet starten.") }
            }
        } catch {
            forget()
            notice = "De training kon niet starten. Je iPhone neemt gewoon op."
        }
    }

    private func attach(_ next: HKWorkoutSession) {
        let builder = next.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: next.workoutConfiguration)
        next.delegate = self
        builder.delegate = self
        session = next
        self.builder = builder
    }

    private func finish() {
        guard let session, running != nil, !saving else { return }
        saving = true
        session.stopActivity(with: Date())
        // Rond ook af als watchOS de stop niet meldt.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, self.session === session else { return }
            self.save(at: Date())
        }
    }

    /// Een andere app of watchOS zelf heeft de training beëindigd. Bewaar wat er is en begin niet vanzelf opnieuw.
    private func interrupted(_ text: String) {
        guard running != nil, !closing else { return }
        reason = text
        skipped = running?.session ?? lastDay?.started
        saving = true
        save(at: Date())
    }

    private func save(at end: Date) {
        guard let builder, let running, !closing else { return }
        closing = true
        let short = end.timeIntervalSince(running.began) < 60
        builder.endCollection(withEnd: end) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.close(short: short) }
        }
    }

    private func close(short: Bool) {
        guard let builder else { return }
        guard !short else {
            builder.discardWorkout()
            done("Korter dan een minuut, dus niet bewaard.")
            return
        }
        // Met een vergrendelde Watch komt er geen training terug, maar ook geen fout. Hij is dan wel bewaard.
        builder.finishWorkout { @Sendable [weak self] _, error in
            let saved = error == nil
            Task { @MainActor in self?.done(saved ? "Training bewaard in Gezondheid." : "De training is niet bewaard.") }
        }
    }

    private func done(_ result: String) {
        session?.end()
        notice = [reason, result].compactMap { $0 }.joined(separator: " ")
        forget()
        if let lastDay { follow(lastDay) }
    }

    private func forget() {
        session = nil
        builder = nil
        running = nil
        saving = false
        closing = false
        reason = nil
        pulse = nil
        pulseAt = nil
        totals = Totals()
        UserDefaults.standard.removeObject(forKey: Self.sessionKey)
    }

    private func collected(_ measured: (bpm: Int, at: Date)?, _ latest: Totals) {
        guard running != nil else { return }
        totals = latest
        if let measured {
            pulse = measured.bpm
            if !heardPulse { heardPulse = true; Self.log.notice("PROEF eerste hartslag") }
            pulseAt = measured.at
        }
        guard let running, !saving else { return }
        apply(SkiWorkoutPlan.next(day: nil, running: running, skipped: nil, now: Date()))
        if Date().timeIntervalSince(lastRefresh) > 300 {
            lastRefresh = Date()
            refresh?()
        }
    }
}

extension SkiWorkout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor [weak self] in
            guard let self, let session = self.session, ObjectIdentifier(session) == id else { return }
            switch toState {
            case .stopped where self.saving: self.save(at: date)
            case .stopped, .ended: self.interrupted("Je Watch heeft de training beëindigd.")
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let id = ObjectIdentifier(workoutSession)
        let other = (error as? HKError)?.code == .errorAnotherWorkoutSessionStarted
        Task { @MainActor [weak self] in
            guard let self, let session = self.session, ObjectIdentifier(session) == id else { return }
            self.interrupted(other ? "Een andere app is een training gestart." : "De training is onderbroken.")
        }
    }
}

extension SkiWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        let beats = HKUnit.count().unitDivided(by: .minute())
        let heart = workoutBuilder.statistics(for: type)
        var measured: (bpm: Int, at: Date)?
        if collectedTypes.contains(type), let part = heart, let latest = part.mostRecentQuantity() {
            let bpm = latest.doubleValue(for: beats)
            if (20...260).contains(bpm) {
                measured = (Int(bpm.rounded()), part.mostRecentQuantityDateInterval()?.end ?? Date())
            }
        }
        let result = measured
        let energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()
        let totals = Totals(average: heart?.averageQuantity().map { Int($0.doubleValue(for: beats).rounded()) },
                            highest: heart?.maximumQuantity().map { Int($0.doubleValue(for: beats).rounded()) },
                            kilocalories: energy.map { Int($0.doubleValue(for: .kilocalorie()).rounded()) })
        Task { @MainActor [weak self] in self?.collected(result, totals) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
