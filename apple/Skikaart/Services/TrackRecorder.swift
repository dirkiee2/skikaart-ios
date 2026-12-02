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
    public var selectedDate: String = TrackAnalyzer.todayDateString()
    public private(set) var days: [String] = []
    public private(set) var points: [TrackPoint] = []
    public private(set) var stats: DayStats = TrackAnalyzer.analyzeDay([])
    public private(set) var trackGeoJSON: String = MapSourcesSnapshot.emptyGeoJSON
    public private(set) var startAlertMessage: String?

    public var onRecordedPoint: ((TrackPoint) -> Void)?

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
        days = ((await files.readJSON("days-index.json", as: [String].self)) ?? []).sorted(by: >)
        await loadDay(selectedDate)
    }

    public func selectDay(_ date: String) {
        selectedDate = date
        Task { await loadDay(date) }
    }

    public func loadDay(_ date: String) async {
        let dayFile: DayFile? = await files.readJSON("days/\(date).json", as: DayFile.self)
        let loaded = dayFile?.points ?? []
        if selectedDate == date {
            points = loaded
            recomputeStats()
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

        recordingAreaId = areaId
        let state = TrackingStateFile(areaId: areaId, startedAt: Date().timeIntervalSince1970 * 1000.0)
        try? await files.writeJSON(state, to: "tracking.json")

        let today = TrackAnalyzer.todayDateString()
        selectedDate = today
        await loadDay(today)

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
    }

    public func clearAlert() {
        startAlertMessage = nil
    }

    private func recomputeStats() {
        stats = TrackAnalyzer.analyzeDay(points)
        if stats.points.count >= 2 {
            let coords = stats.points.map { "[\($0.lon),\($0.lat)]" }.joined(separator: ",")
            trackGeoJSON = #"{"type":"FeatureCollection","features":[{"type":"Feature","geometry":{"type":"LineString","coordinates":["# + coords + #"]},"properties":{}}]}"#
        } else {
            trackGeoJSON = MapSourcesSnapshot.emptyGeoJSON
        }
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
        let points = extracted.map { TrackPoint(t: $0.t, lon: $0.lon, lat: $0.lat, alt: $0.alt, speed: $0.spd, acc: $0.acc) }
        Task { @MainActor [weak self] in
            guard let self, self.isRecording, !points.isEmpty else { return }
            let today = TrackAnalyzer.todayDateString()
            if self.selectedDate == today {
                self.points.append(contentsOf: points)
                self.recomputeStats()
            }
            if let last = points.last {
                self.onRecordedPoint?(last)
            }
            let areaId = self.recordingAreaId
            let prev = self.saveQueue
            self.saveQueue = Task { [files = self.files] in
                await prev?.value
                let relPath = "days/\(today).json"
                var day = (await files.readJSON(relPath, as: DayFile.self)) ?? DayFile(date: today, areaId: areaId, points: [])
                day.points.append(contentsOf: points)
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
