import CoreLocation
import Foundation
import Observation
import UserNotifications

public enum TrackStartOutcome: Sendable, Equatable {
    case started
    case foregroundOnly
    case noPermission
}

/// Neemt een skidag op via CoreLocation (inclusief achtergrondopname in je zak) en bewaart per dag in `Documents/skikaart/days/`.
@MainActor
@Observable
public final class TrackRecorder: NSObject {
    public private(set) var isRecording = false
    public private(set) var startedAt: Date?
    public var selectedDate: String = TrackAnalyzer.todayDateString()
    public private(set) var selectedDayAreaId: String?
    public private(set) var days: [String] = []
    public private(set) var daySummaries: [String: TrackDaySummary] = [:]
    public private(set) var points: [TrackPoint] = []
    public private(set) var stats: DayStats = TrackAnalyzer.analyzeDay([])
    public private(set) var trackGeoJSON: String = MapSourcesSnapshot.emptyGeoJSON
    public private(set) var startAlertMessage: String?

    /// Live statistieken van vandaag (blijven actueel tijdens opnemen, ook als de gebruiker een eerdere dag bekijkt).
    public private(set) var livePoints: [TrackPoint] = []
    public private(set) var liveStats: DayStats = TrackAnalyzer.analyzeDay([])
    public private(set) var liveAreaId: String?

    public var onRecordedPoint: ((TrackPoint) -> Void)?
    public var onStatsChanged: (() -> Void)?

    private let files: FileStore
    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private var recordingAreaId: String?
    private var saveQueue: Task<Void, Never>?

    public init(files: FileStore = .shared) {
        self.files = files
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 8
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
    }

    public func loadInitialState() async {
        let index = ((await files.readJSON("days-index.json", as: [String].self)) ?? []).sorted(by: >)
        days = index

        let today = TrackAnalyzer.todayDateString()
        selectedDate = today
        await loadDay(today)
        livePoints = points
        liveStats = stats
        liveAreaId = selectedDayAreaId

        // Laad samenvattingen voor alle opgenomen dagen zodat de daglijst direct afstand, afdalingen en snelheid toont.
        await refreshDaySummaries(for: index)
    }

    public func refreshDaySummaries(for dates: [String]? = nil) async {
        let targets = dates ?? days
        for date in targets {
            let today = TrackAnalyzer.todayDateString()
            if date == today && (!livePoints.isEmpty || isRecording) {
                daySummaries[date] = TrackDaySummary(date: date, areaId: liveAreaId ?? recordingAreaId, stats: liveStats)
                continue
            }
            if let dayFile: DayFile = await files.readJSON("days/\(date).json", as: DayFile.self) {
                let s = TrackAnalyzer.analyzeDay(dayFile.points)
                daySummaries[date] = TrackDaySummary(date: date, areaId: dayFile.areaId, stats: s)
            }
        }
    }

    public func selectDay(_ date: String) {
        selectedDate = date
        Task { await loadDay(date) }
    }

    public func loadDay(_ date: String) async {
        let today = TrackAnalyzer.todayDateString()
        if date == today && isRecording && !livePoints.isEmpty {
            if selectedDate == date {
                selectedDayAreaId = liveAreaId ?? recordingAreaId
                points = livePoints
                recomputeStats()
            }
            return
        }
        let dayFile: DayFile? = await files.readJSON("days/\(date).json", as: DayFile.self)
        let loaded = dayFile?.points ?? []
        let analyzed = TrackAnalyzer.analyzeDay(loaded)
        if !loaded.isEmpty {
            daySummaries[date] = TrackDaySummary(date: date, areaId: dayFile?.areaId, stats: analyzed)
        }
        if date == today {
            livePoints = loaded
            liveStats = analyzed
            liveAreaId = dayFile?.areaId
        }
        if selectedDate == date {
            selectedDayAreaId = dayFile?.areaId
            points = loaded
            stats = analyzed
            trackGeoJSON = TrackAnalyzer.geoJSON(for: analyzed.points)
            onStatsChanged?()
        }
    }

    /// Laadt een volledige dag-snapshot voor het dagdetailscherm zonder een lopende opname van vandaag te verstoren.
    public func loadDaySnapshot(_ date: String) async -> TrackDayData {
        let today = TrackAnalyzer.todayDateString()
        if date == today && (isRecording || !livePoints.isEmpty) {
            let areaId = liveAreaId ?? recordingAreaId
            let geo = TrackAnalyzer.geoJSON(for: liveStats.points)
            return TrackDayData(date: date, areaId: areaId, points: livePoints, stats: liveStats, trackGeoJSON: geo)
        }
        let dayFile: DayFile? = await files.readJSON("days/\(date).json", as: DayFile.self)
        let pts = dayFile?.points ?? []
        let analyzed = TrackAnalyzer.analyzeDay(pts)
        if !pts.isEmpty {
            daySummaries[date] = TrackDaySummary(date: date, areaId: dayFile?.areaId, stats: analyzed)
        }
        let geo = TrackAnalyzer.geoJSON(for: analyzed.points)
        return TrackDayData(date: date, areaId: dayFile?.areaId, points: pts, stats: analyzed, trackGeoJSON: geo)
    }

    /// Slaat een automatisch herkende `areaId` op bij een opgenomen dag (voor gebiedsnaam in de daglijst).
    public func persistAreaId(_ areaId: String, for date: String) {
        if date == TrackAnalyzer.todayDateString() {
            if recordingAreaId == nil { recordingAreaId = areaId }
            if liveAreaId == nil { liveAreaId = areaId }
        }
        if selectedDate == date && selectedDayAreaId == nil {
            selectedDayAreaId = areaId
        }
        if let existing = daySummaries[date], existing.areaId == nil {
            daySummaries[date] = TrackDaySummary(
                date: date,
                areaId: areaId,
                stats: date == TrackAnalyzer.todayDateString() ? liveStats : stats
            )
        }
        let prev = saveQueue
        saveQueue = Task { [files = self.files] in
            await prev?.value
            let relPath = "days/\(date).json"
            guard var day = await files.readJSON(relPath, as: DayFile.self), day.areaId == nil else { return }
            day.areaId = areaId
            try? await files.writeJSON(day, to: relPath)
        }
    }

    /// Verwijdert een opgeslagen skidag (handig om bijv. een testrondje op te ruimen).
    public func deleteDay(_ date: String) async {
        let today = TrackAnalyzer.todayDateString()
        guard !(isRecording && date == today) else { return }

        await saveQueue?.value
        await files.delete("days/\(date).json")
        var index = (await files.readJSON("days-index.json", as: [String].self)) ?? []
        index.removeAll { $0 == date }
        try? await files.writeJSON(index, to: "days-index.json")

        days = index.sorted(by: >)
        daySummaries.removeValue(forKey: date)
        if date == today {
            livePoints = []
            liveStats = TrackAnalyzer.analyzeDay([])
            liveAreaId = nil
        }
        if selectedDate == date {
            selectedDate = today
            if date == today {
                points = []
                selectedDayAreaId = nil
                recomputeStats()
            } else {
                await loadDay(today)
            }
        }
    }

    @discardableResult
    public func start(areaId: String?, askNotifications: Bool = true) async -> TrackStartOutcome {
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            startAlertMessage = "Zet locatie aan voor de Skikaart in Instellingen › Privacy › Locatievoorzieningen."
            return .noPermission
        }
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }

        let now = Date()
        startedAt = now
        recordingAreaId = areaId
        let state = TrackingStateFile(areaId: areaId, startedAt: now.timeIntervalSince1970 * 1000.0)
        try? await files.writeJSON(state, to: "tracking.json")

        let today = TrackAnalyzer.todayDateString()
        selectedDate = today
        await loadDay(today)
        if selectedDayAreaId == nil {
            selectedDayAreaId = areaId
        }
        if liveAreaId == nil {
            liveAreaId = areaId
        }

        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        backgroundSession = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        isRecording = true

        // Meldingstoestemming pas vragen zodra opnemen loopt (nooit vooraf).
        if askNotifications {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
        }

        if manager.authorizationStatus == .authorizedWhenInUse {
            startAlertMessage = "Kies in Instellingen › Skikaart › Locatie voor \"Altijd\", dan gaat het opnemen door als je telefoon in je zak zit."
            return .foregroundOnly
        }
        return .started
    }

    public func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        isRecording = false
        startedAt = nil
        Task { [files = self.files] in
            await files.delete("tracking.json")
        }
    }

    public func clearAlert() {
        startAlertMessage = nil
    }

    /// Alle dagen met opgeslagen punten (nieuwste eerst), inclusief vandaag zodra er punten zijn.
    public var recordedDays: [String] {
        var set = Set(days)
        let today = TrackAnalyzer.todayDateString()
        if !livePoints.isEmpty {
            set.insert(today)
        }
        return set.sorted(by: >)
    }

    /// Chronologische lijst van alle afdalingen en liftritten van de geselecteerde dag.
    public var timelineSegments: [TrackSegment] {
        stats.timelineSegments
    }

    /// Gelijkmatig bemonsterde GPS-coördinaten (`[lon, lat]`) van één segment voor snelle piste-/liftherkenning.
    public func sampledCoords(for segment: TrackSegment, maxPoints: Int = 20) -> [[Double]] {
        TrackAnalyzer.sampledCoords(for: segment, in: stats.points, maxPoints: maxPoints)
    }

    /// Kaartgrenzen (`[w, s, e, n]`) voor één opgenomen segment om erop in te zoomen.
    public func bounds(for segment: TrackSegment) -> [Double]? {
        TrackAnalyzer.bounds(for: segment, in: stats.points)
    }

    private func recomputeStats() {
        stats = TrackAnalyzer.analyzeDay(points)
        trackGeoJSON = TrackAnalyzer.geoJSON(for: stats.points)
        if selectedDate == TrackAnalyzer.todayDateString() {
            livePoints = points
            liveStats = stats
            liveAreaId = selectedDayAreaId ?? recordingAreaId
        }
        if !points.isEmpty {
            daySummaries[selectedDate] = TrackDaySummary(
                date: selectedDate,
                areaId: selectedDayAreaId ?? recordingAreaId,
                stats: stats
            )
        }
        onStatsChanged?()
    }
}

extension TrackRecorder: CLLocationManagerDelegate {
    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // CLLocation is NSObject; kopieer waarden niet over grenzen maar zet op MainActor direct om.
        let extracted: [(t: Double, lon: Double, lat: Double, alt: Double?, spd: Double?, acc: Double?)] = locations.map { loc in
            (
                loc.timestamp.timeIntervalSince1970 * 1000.0,
                loc.coordinate.longitude,
                loc.coordinate.latitude,
                loc.verticalAccuracy >= 0 ? loc.altitude : nil,
                loc.speed >= 0 ? loc.speed : nil,
                loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : nil
            )
        }
        let newPoints = extracted.map { TrackPoint(t: $0.t, lon: $0.lon, lat: $0.lat, alt: $0.alt, speed: $0.spd, acc: $0.acc) }
        Task { @MainActor [weak self] in
            guard let self, self.isRecording, !newPoints.isEmpty else { return }
            let today = TrackAnalyzer.todayDateString()
            self.livePoints.append(contentsOf: newPoints)
            self.liveStats = TrackAnalyzer.analyzeDay(self.livePoints)
            self.daySummaries[today] = TrackDaySummary(
                date: today,
                areaId: self.liveAreaId ?? self.recordingAreaId,
                stats: self.liveStats
            )
            if !self.days.contains(today) {
                self.days = (self.days + [today]).sorted(by: >)
            }
            if self.selectedDate == today {
                self.points = self.livePoints
                self.stats = self.liveStats
                self.trackGeoJSON = TrackAnalyzer.geoJSON(for: self.stats.points)
            }
            self.onStatsChanged?()
            if let last = newPoints.last {
                self.onRecordedPoint?(last)
            }
            let areaId = self.recordingAreaId ?? self.liveAreaId
            let prev = self.saveQueue
            self.saveQueue = Task { [files = self.files] in
                await prev?.value
                let relPath = "days/\(today).json"
                var day = (await files.readJSON(relPath, as: DayFile.self)) ?? DayFile(date: today, areaId: areaId, points: [])
                if day.areaId == nil, let areaId {
                    day.areaId = areaId
                }
                day.points.append(contentsOf: newPoints)
                try? await files.writeJSON(day, to: relPath)
                var index = (await files.readJSON("days-index.json", as: [String].self)) ?? []
                if !index.contains(today) {
                    index.append(today)
                    try? await files.writeJSON(index, to: "days-index.json")
                    let sorted = index.sorted(by: >)
                    await MainActor.run { [weak self] in
                        self?.days = sorted
                    }
                }
            }
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.isRecording else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            }
        }
    }
}
