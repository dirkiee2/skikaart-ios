import CoreLocation
import Foundation
import Observation
import UserNotifications

public enum TrackStartOutcome: Sendable, Equatable {
    case started
    case alreadyStarting
    case noPermission
    case unavailableStorage
}

/// Neemt een skidag op via CoreLocation (inclusief achtergrondopname in je zak) en bewaart per dag in `Documents/skikaart/days/`.
@MainActor
@Observable
public final class TrackRecorder: NSObject {
    public private(set) var isRecording = false
    public private(set) var startedAt: Date?
    public private(set) var isStarting = false
    public private(set) var latestFix: Date?
    public private(set) var interruptedSession: TrackingStateFile?
    public private(set) var storageWarning: String?
    public var onForcedStop: (() -> Void)?
    /// De skiër gaat weer op pad terwijl de opname op pauze staat.
    public var onMovedWhilePaused: (() -> Void)?
    private var pauseState = RecordingPause()
    /// Metingen van vóór de start of het hervatten tellen niet mee.
    private var acceptSince: Date?
    public var pausedAt: Date? { pauseState.since }
    public var isPaused: Bool { pausedAt != nil }
    /// Begintijd voor de teller, zonder pauzes. `startedAt` blijft de vaste herkenning van de opname.
    public var clockStart: Date? { startedAt.map(pauseState.clockStart) }
    private var permissionRequest: CheckedContinuation<Bool, Never>?

    public var selectedDate: String = TrackAnalyzer.todayDateString()
    public private(set) var selectedDayAreaId: String?
    public private(set) var selectedDayLocationName: String?
    public private(set) var selectedDaySource: String?
    public private(set) var days: [String] = []
    public private(set) var daySummaries: [String: TrackDaySummary] = [:]
    /// Pas waar als alle eerdere dagen zijn doorgerekend. Eerder kan een record ten onrechte nieuw lijken.
    public private(set) var summariesReady = false
    public private(set) var points: [TrackPoint] = []
    public private(set) var stats: DayStats = TrackAnalyzer.analyzeDay([])
    public private(set) var startAlertMessage: String?

    /// Live statistieken van vandaag (blijven actueel tijdens opnemen, ook als de gebruiker een eerdere dag bekijkt).
    public private(set) var livePoints: [TrackPoint] = []
    /// De dag waar de live cijfers bij horen. Na middernacht is dat gisteren, tot `refreshDay` of een nieuwe opname.
    public private(set) var liveDate = TrackAnalyzer.todayDateString()
    public private(set) var liveStats: DayStats = TrackAnalyzer.analyzeDay([])
    public private(set) var liveAreaId: String?
    public private(set) var liveLocationName: String?
    public private(set) var liveSource: String?

    public var onRecordedPoint: ((TrackPoint) -> Void)?
    public var onStatsChanged: (() -> Void)?

    private let files: FileStore
    private let manager = CLLocationManager()
    private var backgroundSession: CLBackgroundActivitySession?
    private var recordingAreaId: String?
    private var saveQueue: Task<Void, Never>?
    private var summaryTask: Task<Void, Never>?
    /// Wijzigingsdatum van het dagbestand waarop een samenvatting is gebaseerd.
    private var summaryFileDates: [String: Date] = [:]
    /// Telt importeren en verwijderen, zodat een oudere berekening nieuwe gegevens nooit overschrijft.
    private var dayRevision = 0
    private var cadence = TrackUpdateCadence()
    private var analysisID = UUID()
    private var finalRefresh: Task<Void, Never>?
    private var analyzedCount = 0
    private(set) var foreground = true
    private var isImporting = false
    private var isDeleting = false
    private static let saveWarning = "Je spoor is nog niet volledig opgeslagen. Controleer de vrije opslagruimte."


    /// Alleen tests zetten de klok op een andere dag.
    var clock: () -> Date = { Date() }
    private func todayString() -> String { TrackAnalyzer.todayDateString(clock()) }

    public init(files: FileStore = .shared) {
        self.files = files
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 8
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
    }

    public func loadInitialState() async {
        do { try await files.recoverTrackBlocks() }
        catch { storageWarning = "Een deel van je opname kon niet worden hersteld. De bestanden blijven bewaard." }
        let index = ((await files.readJSON("days-index.json", as: [String].self)) ?? []).sorted(by: >)
        days = index

        let today = todayString()
        if let saved = await files.readJSON("tracking.json", as: TrackingStateFile.self) {
            let start = Date(timeIntervalSince1970: saved.startedAt / 1000)
            if Calendar.current.isDate(start, inSameDayAs: clock()) {
                interruptedSession = saved
            } else {
                await files.delete("tracking.json")
            }
        }
        selectedDate = today
        await loadDay(today)
        livePoints = points
        liveStats = stats
        liveAreaId = selectedDayAreaId
        liveLocationName = selectedDayLocationName
        liveSource = selectedDaySource

        // Samenvattingen voor de daglijst op de achtergrond laden. De kaart hoeft daar niet op te wachten.
        Task {
            await refreshDaySummaries(for: index)
            summariesReady = true
        }
    }

    private static func analyze(_ points: [TrackPoint]) async -> DayStats {
        await Task.detached(priority: .userInitiated) { TrackAnalyzer.analyzeDay(points) }.value
    }

    /// Berekent alleen dagen die nog geen samenvatting hebben of waarvan het bestand is gewijzigd.
    public func refreshDaySummaries(for dates: [String]? = nil) async {
        let previous = summaryTask
        let task = Task {
            await previous?.value
            await updateSummaries(for: dates ?? days)
        }
        summaryTask = task
        await task.value
    }

    private func updateSummaries(for targets: [String]) async {
        for date in targets {
            if date == liveDate && (!livePoints.isEmpty || isRecording) {
                daySummaries[date] = TrackDaySummary(
                    date: date,
                    areaId: liveAreaId ?? recordingAreaId,
                    locationName: liveLocationName,
                    source: liveSource,
                    stats: liveStats
                )
                continue
            }
            let path = "days/\(date).json"
            let modified = await files.modificationDate(path)
            if daySummaries[date] != nil, let modified, summaryFileDates[date] == modified { continue }
            let revision = dayRevision
            if let dayFile: DayFile = await files.readJSON(path, as: DayFile.self) {
                let s = await Self.analyze(dayFile.points)
                guard revision == dayRevision, !(isRecording && date == liveDate) else { continue }
                summaryFileDates[date] = modified
                daySummaries[date] = TrackDaySummary(
                    date: date,
                    areaId: dayFile.areaId,
                    locationName: dayFile.locationName,
                    source: dayFile.source,
                    stats: s
                )
            }
        }
    }

    public func selectDay(_ date: String) {
        selectedDate = date
        Task { await loadDay(date) }
    }

    /// Bij terugkeer in de app en rond middernacht. De app blijft 's nachts vaak in het geheugen:
    /// begin dan met een lege dag. De vorige dag blijft bewaard bij je skidagen.
    public func refreshDay() async {
        _ = stopIfDayPassed()
        guard !isRecording, !isStarting else { return }
        let today = todayString()
        if liveDate != today {
            if interruptedSession != nil { discardInterruption() }
            if selectedDate == liveDate { selectedDate = today }
            await loadDay(today)
            if selectedDate == today { return }
        }
        await loadDay(selectedDate)
    }

    public func loadDay(_ date: String) async {
        if !isRecording { await saveQueue?.value }
        let today = todayString()
        if date == liveDate && isRecording {
            if selectedDate == date {
                selectedDayAreaId = liveAreaId ?? recordingAreaId
                selectedDayLocationName = liveLocationName
                selectedDaySource = liveSource
                points = livePoints
                recomputeStats()
            }
            return
        }
        let revision = dayRevision
        let dayFile: DayFile? = await files.readJSON("days/\(date).json", as: DayFile.self)
        let loaded = dayFile?.points ?? []
        let analyzed = await Self.analyze(loaded)
        if date == liveDate && isRecording { return }
        guard revision == dayRevision else { return await loadDay(date) }
        if !loaded.isEmpty {
            daySummaries[date] = TrackDaySummary(
                date: date,
                areaId: dayFile?.areaId,
                locationName: dayFile?.locationName,
                source: dayFile?.source,
                stats: analyzed
            )
        }
        if date == today && !isRecording {
            liveDate = today
            livePoints = loaded
            liveStats = analyzed
            liveAreaId = dayFile?.areaId
            liveLocationName = dayFile?.locationName
            liveSource = dayFile?.source
        }
        if selectedDate == date {
            selectedDayAreaId = dayFile?.areaId
            selectedDayLocationName = dayFile?.locationName
            selectedDaySource = dayFile?.source
            points = loaded
            stats = analyzed
            onStatsChanged?()
        }
    }

    /// Laadt een volledige dag-snapshot voor het dagdetailscherm zonder een lopende opname van vandaag te verstoren.
    public func loadDaySnapshot(_ date: String) async -> TrackDayData {
        if date == liveDate && (isRecording || !livePoints.isEmpty) {
            let areaId = liveAreaId ?? recordingAreaId
            return TrackDayData(
                date: date,
                areaId: areaId,
                locationName: liveLocationName,
                source: liveSource,
                points: livePoints,
                stats: liveStats
            )
        }
        let revision = dayRevision
        let dayFile: DayFile? = await files.readJSON("days/\(date).json", as: DayFile.self)
        let pts = dayFile?.points ?? []
        let analyzed = await Self.analyze(pts)
        if !pts.isEmpty, revision == dayRevision {
            daySummaries[date] = TrackDaySummary(
                date: date,
                areaId: dayFile?.areaId,
                locationName: dayFile?.locationName,
                source: dayFile?.source,
                stats: analyzed
            )
        }
        return TrackDayData(
            date: date,
            areaId: dayFile?.areaId,
            locationName: dayFile?.locationName,
            source: dayFile?.source,
            points: pts,
            stats: analyzed
        )
    }

    /// Importeert één of meer geparste skidagen (uit `.slopes` of `.gpx`) met automatische deduplicatie en gebiedskoppeling.
    public func importDays(
        _ imported: [ImportedSkiDay],
        resolveAreaId: (@MainActor (TrackPoint) async -> String?)? = nil
    ) async -> TrackImportSummary {
        guard !isRecording, !isStarting, !isDeleting, !isImporting else {
            return TrackImportSummary(importedDates: [], addedDays: 0, mergedDays: 0, duplicateDays: 0,
                                      failedFiles: ["Stop de opname of wacht tot de lopende bewerking is voltooid."])
        }
        isImporting = true
        defer { isImporting = false }
        guard !imported.isEmpty else {
            return TrackImportSummary(importedDates: [], addedDays: 0, mergedDays: 0, duplicateDays: 0, failedFiles: [])
        }

        await saveQueue?.value

        // Combineer eventuele meerdere bestanden van dezelfde kalenderdag eerst samen.
        var groupedByDate: [String: (locationName: String?, source: String, points: [TrackPoint])] = [:]
        for item in imported {
            if var existing = groupedByDate[item.date] {
                existing.points.append(contentsOf: item.points)
                if existing.locationName == nil {
                    existing.locationName = item.locationName
                }
                groupedByDate[item.date] = existing
            } else {
                groupedByDate[item.date] = (item.locationName, item.source, item.points)
            }
        }

        var index = (await files.readJSON("days-index.json", as: [String].self)) ?? []
        var importedDates: [String] = []
        var failures: [String] = []
        var addedDays = 0
        var mergedDays = 0
        var duplicateDays = 0
        let today = todayString()

        for date in groupedByDate.keys.sorted() {
            guard let bundle = groupedByDate[date] else { continue }
            let relPath = "days/\(date).json"
            do { try await files.prepareRecording(date: date) }
            catch { failures.append(date); continue }
            let existingFile = await files.readJSON(relPath, as: DayFile.self)

            let merged = TrackAnalyzer.mergePoints(existingFile?.points ?? [], with: bundle.points)
            guard merged.points.count >= 2 else { continue }

            var resolvedAreaId = existingFile?.areaId
            if resolvedAreaId == nil, let resolver = resolveAreaId {
                let midpoint = merged.points[merged.points.count / 2]
                resolvedAreaId = await resolver(midpoint)
                if resolvedAreaId == nil, let first = merged.points.first {
                    resolvedAreaId = await resolver(first)
                }
            }

            let resolvedLocationName = existingFile?.locationName ?? bundle.locationName
            let resolvedSource = existingFile?.source ?? (existingFile == nil ? bundle.source : nil)

            let metadataChanged = (resolvedAreaId != existingFile?.areaId)
                || (resolvedLocationName != existingFile?.locationName)

            if existingFile != nil && merged.addedCount == 0 {
                if metadataChanged {
                    let updated = DayFile(
                        date: date,
                        areaId: resolvedAreaId,
                        locationName: resolvedLocationName,
                        source: resolvedSource,
                        points: merged.points
                    )
                    do { try await files.writeJSON(updated, to: relPath) }
                    catch { failures.append(date); continue }
                }
                duplicateDays += 1
            } else {
                let dayFile = DayFile(
                    date: date,
                    areaId: resolvedAreaId,
                    locationName: resolvedLocationName,
                    source: resolvedSource,
                    points: merged.points
                )
                do { try await files.writeJSON(dayFile, to: relPath) }
                catch { failures.append(date); continue }
                if existingFile == nil { addedDays += 1 } else { mergedDays += 1 }
            }

            if !index.contains(date) {
                index.append(date)
            }
            importedDates.append(date)

            let analyzed = await Self.analyze(merged.points)
            dayRevision += 1
            daySummaries[date] = TrackDaySummary(
                date: date,
                areaId: resolvedAreaId,
                locationName: resolvedLocationName,
                source: resolvedSource,
                stats: analyzed
            )

            if date == today && !isRecording {
                liveDate = today
                livePoints = merged.points
                liveStats = analyzed
                liveAreaId = resolvedAreaId
                liveLocationName = resolvedLocationName
                liveSource = resolvedSource
            }
            if selectedDate == date && !(date == today && isRecording) {
                selectedDayAreaId = resolvedAreaId
                selectedDayLocationName = resolvedLocationName
                selectedDaySource = resolvedSource
                points = merged.points
                stats = analyzed
                onStatsChanged?()
            }
        }

        let sortedIndex = Array(Set(index)).sorted(by: >)
        do { try await files.writeJSON(sortedIndex, to: "days-index.json") }
        catch { storageWarning = "Kon de lijst met geïmporteerde dagen niet opslaan." }
        days = sortedIndex

        return TrackImportSummary(
            importedDates: importedDates.sorted(by: >),
            addedDays: addedDays,
            mergedDays: mergedDays,
            duplicateDays: duplicateDays,
            failedFiles: failures
        )
    }

    /// Slaat een automatisch herkende `areaId` op bij een opgenomen dag (voor gebiedsnaam in de daglijst).
    public func persistAreaId(_ areaId: String, for date: String) {
        if date == liveDate {
            if recordingAreaId == nil { recordingAreaId = areaId }
            if liveAreaId == nil { liveAreaId = areaId }
        }
        if selectedDate == date && selectedDayAreaId == nil {
            selectedDayAreaId = areaId
        }
        if let existing = daySummaries[date], existing.areaId == nil {
            daySummaries[date] = existing.withAreaId(areaId)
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
        let today = todayString()
        guard !(isRecording && date == liveDate), !isStarting, !isDeleting, !isImporting else { return }
        isDeleting = true
        defer { isDeleting = false }

        await saveQueue?.value
        await files.delete("days/\(date).pending")
        await files.delete("days/\(date).json")
        var index = (await files.readJSON("days-index.json", as: [String].self)) ?? []
        index.removeAll { $0 == date }
        try? await files.writeJSON(index, to: "days-index.json")

        days = index.sorted(by: >)
        dayRevision += 1
        daySummaries.removeValue(forKey: date)
        summaryFileDates.removeValue(forKey: date)
        if date == liveDate {
            discardInterruption()
            livePoints = []
            liveStats = TrackAnalyzer.analyzeDay([])
            liveAreaId = nil
            liveLocationName = nil
            liveSource = nil
        }
        if selectedDate == date {
            selectedDate = today
            if date == today {
                points = []
                selectedDayAreaId = nil
                selectedDayLocationName = nil
                selectedDaySource = nil
                recomputeStats()
            } else {
                await loadDay(today)
            }
        }
    }

    @discardableResult
    public func start(areaId: String?, askNotifications: Bool = true) async -> TrackStartOutcome {
        guard !isStarting, !isRecording, !isImporting, !isDeleting else { return .alreadyStarting }
        isStarting = true
        defer { isStarting = false }
        startAlertMessage = nil
        if manager.authorizationStatus == .notDetermined {
            let granted = await withCheckedContinuation { continuation in
                permissionRequest = continuation
                manager.requestWhenInUseAuthorization()
            }
            if !granted {
                startAlertMessage = Self.permissionMessage
                return .noPermission
            }
        }

        await saveQueue?.value
        let today = todayString()
        do { try await files.prepareRecording(date: today) }
        catch {
            startAlertMessage = "De eerdere opname kon niet worden geopend. Het bestand is behouden. Controleer de vrije opslagruimte."
            return .unavailableStorage
        }
        selectedDate = today
        await loadDay(today)
        guard canRecord else {
            startAlertMessage = Self.permissionMessage
            return .noPermission
        }

        let now = Date()
        let id = interruptedSession?.areaId ?? areaId
        let state = TrackingStateFile(areaId: id, startedAt: now.timeIntervalSince1970 * 1000)
        storageWarning = nil
        do {
            try await files.writeJSON(state, to: "tracking.json")
        } catch {
            storageWarning = "Onderbrekingen kunnen niet worden hersteld. Controleer de vrije opslagruimte."
        }
        guard canRecord else {
            startAlertMessage = Self.permissionMessage
            await files.delete("tracking.json")
            return .noPermission
        }
        beginRecording(areaId: id, now: now)

        // Meldingstoestemming pas vragen zodra opnemen loopt (nooit vooraf).
        if askNotifications {
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            }
        }

        return .started
    }

    func beginRecording(areaId id: String?, now: Date) {
        cadence = TrackUpdateCadence()
        liveDate = TrackAnalyzer.todayDateString(now)
        analyzedCount = livePoints.count
        startedAt = now
        acceptSince = now
        pauseState = RecordingPause()
        latestFix = nil
        interruptedSession = nil
        recordingAreaId = id
        if selectedDayAreaId == nil { selectedDayAreaId = id }
        if liveAreaId == nil { liveAreaId = id }

        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        backgroundSession = CLBackgroundActivitySession()
        usePreciseLocation(true)
        manager.startUpdatingLocation()
        isRecording = true
    }

    /// Tijdens een pauze volstaat een zuinige, grove meting. Die blijft op het toestel en komt niet in het spoor.
    /// De achtergrondsessie blijft actief, zodat hervatten ook werkt vanaf het toegangsscherm en de Watch.
    private func usePreciseLocation(_ precise: Bool) {
        manager.desiredAccuracy = precise ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        manager.distanceFilter = precise ? 8 : 50
    }

    public func pause(at now: Date = Date()) {
        guard isRecording, !isPaused, let startedAt else { return }
        finishStats(date: TrackAnalyzer.todayDateString(startedAt))
        pauseState.begin(at: now, near: latestFix == nil ? nil : livePoints.last)
        usePreciseLocation(false)
    }

    public func resume(at now: Date = Date()) {
        guard isRecording, isPaused, !stopIfDayPassed() else { return }
        pauseState.end(at: now)
        acceptSince = now
        latestFix = nil
        cadence = TrackUpdateCadence()
        usePreciseLocation(true)
    }

    /// Een vergeten opname of pauze loopt niet door in de volgende dag.
    private func stopIfDayPassed() -> Bool {
        guard let startedAt, !Calendar.current.isDate(startedAt, inSameDayAs: clock()) else { return false }
        startAlertMessage = "De skidag is afgelopen. Start een nieuwe opname voor vandaag."
        if let onForcedStop { onForcedStop() } else { stop() }
        return true
    }

    private static let permissionMessage = "Geen opname. Geef Skikaart toegang tot je locatie in Instellingen."

    var canRecord: Bool {
        manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
    }

    public func discardInterruption() {
        interruptedSession = nil
        let previous = saveQueue
        saveQueue = Task { [files] in
            await previous?.value
            await files.delete("tracking.json")
        }
    }

    private func permissionLost() {
        guard isRecording else { return }
        startAlertMessage = "De opname is gestopt omdat locatietoegang is ingetrokken."
        if let onForcedStop { onForcedStop() } else { stop() }
    }

    public func stop() {
        if let startedAt {
            let date = TrackAnalyzer.todayDateString(startedAt)
            finishStats(date: date)
            let previous = saveQueue
            let snapshot = livePoints
            let area = recordingAreaId ?? liveAreaId
            saveQueue = Task { [files] in
                await previous?.value
                do {
                    if self.storageWarning == Self.saveWarning {
                        // Herstel ook een eerder mislukt blok vanuit de volledige opname in het geheugen.
                        try await files.restoreTrackSnapshot(date: date, areaId: area, samples: snapshot)
                        self.storageWarning = nil
                    }
                    try await files.commitTrackBlock(date: date)
                } catch { self.storageWarning = Self.saveWarning }
            }
        }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        isRecording = false
        startedAt = nil
        acceptSince = nil
        pauseState = RecordingPause()
        latestFix = nil
        discardInterruption()
    }

    public func clearAlert() {
        startAlertMessage = nil
    }

    /// Alle dagen met opgeslagen punten (nieuwste eerst), inclusief de lopende dag zodra er punten zijn.
    public var recordedDays: [String] {
        var set = Set(days)
        if !livePoints.isEmpty {
            set.insert(liveDate)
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

    func setForeground(_ active: Bool) {
        foreground = active
        finalRefresh?.cancel()
        finalRefresh = nil
        // Ook bij het verlaten van de app, zodat widget en Live Activity met de laatste cijfers verdergaan.
        if isRecording, let startedAt, !stopIfDayPassed() {
            finishStats(date: TrackAnalyzer.todayDateString(startedAt))
        }
    }

    func prepareToStop() {
        if let startedAt { finishStats(date: TrackAnalyzer.todayDateString(startedAt)) }
    }

    private func finishStats(date: String) {
        finalRefresh?.cancel()
        finalRefresh = nil
        analysisID = UUID()
        guard analyzedCount != livePoints.count else { return }
        publish(TrackAnalyzer.analyzeDay(livePoints), count: livePoints.count, date: date)
    }

    private func publish(_ result: DayStats, count: Int, date: String) {
        analyzedCount = count
        liveStats = result
        daySummaries[date] = TrackDaySummary(date: date, areaId: liveAreaId ?? recordingAreaId,
            locationName: liveLocationName, source: liveSource, stats: result)
        if selectedDate == date {
            points = count == livePoints.count ? livePoints : Array(livePoints.prefix(count))
            stats = result
        }
        onStatsChanged?()
    }

    private func record(_ newPoints: [TrackPoint], now: Date, date: String) {
        guard let newest = newPoints.last else { return }
        latestFix = Date(timeIntervalSince1970: newest.t / 1000)
        livePoints.append(contentsOf: newPoints)
        if !days.contains(date) { days = (days + [date]).sorted(by: >) }
        let area = recordingAreaId ?? liveAreaId
        let previous = saveQueue
        saveQueue = Task { [files] in
            await previous?.value
            do {
                try await files.saveTrackBlock(date: date, areaId: area, samples: newPoints)
            } catch { self.storageWarning = Self.saveWarning }
        }
        if now.timeIntervalSince1970 - newest.t / 1000 < 30 { onRecordedPoint?(newest) }
        guard cadence.shouldUpdate(at: now, foreground: foreground) else {
            // Toon ook het laatste punt als de skiër stilstaat en Core Location niets meer aanlevert.
            if finalRefresh == nil {
                let delay = foreground ? 5 : 20
                finalRefresh = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    guard let self, self.isRecording else { return }
                    self.finalRefresh = nil
                    self.analyzeSnapshot(date: date)
                }
            }
            return
        }
        finalRefresh?.cancel()
        finalRefresh = nil
        analyzeSnapshot(date: date)
    }

    private func analyzeSnapshot(date: String) {
        let token = UUID()
        analysisID = token
        let snapshot = livePoints
        Task { [weak self] in
            let result = await Task.detached(priority: .utility) { TrackAnalyzer.analyzeDay(snapshot) }.value
            guard let self, self.analysisID == token, self.isRecording else { return }
            self.publish(result, count: snapshot.count, date: date)
        }
    }

    private func recomputeStats() {
        stats = TrackAnalyzer.analyzeDay(points)
        if selectedDate == liveDate {
            livePoints = points
            liveStats = stats
            liveAreaId = selectedDayAreaId ?? recordingAreaId
            liveLocationName = selectedDayLocationName
            liveSource = selectedDaySource
        }
        if !points.isEmpty {
            daySummaries[selectedDate] = TrackDaySummary(
                date: selectedDate,
                areaId: selectedDayAreaId ?? recordingAreaId,
                locationName: selectedDayLocationName,
                source: selectedDaySource,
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
        let samples = extracted.map { TrackPoint(t: $0.t, lon: $0.lon, lat: $0.lat, alt: $0.alt, speed: $0.spd, acc: $0.acc) }
        Task { @MainActor [weak self] in self?.receive(samples, now: Date()) }
    }

    func receive(_ samples: [TrackPoint], now: Date) {
        guard isRecording, let startedAt, let acceptSince, !stopIfDayPassed() else { return }
        guard !isPaused else {
            for sample in samples where pauseState.movedAway(sample) { onMovedWhilePaused?() }
            return
        }
        let newPoints = Self.acceptedSamples(samples, since: acceptSince, after: livePoints.last, now: now)
        record(newPoints, now: now, date: TrackAnalyzer.todayDateString(startedAt))
    }

    nonisolated static func acceptedSamples(_ samples: [TrackPoint], since start: Date, after last: TrackPoint?, now: Date) -> [TrackPoint] {
        var previous = last
        let earliest = start.timeIntervalSince1970 * 1000 - 1000
        let latest = now.timeIntervalSince1970 * 1000 + 1000
        return samples.filter { point in
            guard point.t >= earliest, point.t <= latest,
                  (-180...180).contains(point.lon), (-90...90).contains(point.lat),
                  point.alt?.isFinite != false, point.speed?.isFinite != false,
                  let accuracy = point.acc, (0...65).contains(accuracy) else { return false }
            if let prev = previous {
                let elapsed = (point.t - prev.t) / 1000
                guard elapsed > 0, TrackAnalyzer.meters(prev, point) <= 54 * elapsed else { return false }
            }
            previous = point
            return true
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self, self.manager.authorizationStatus != .notDetermined else { return }
            let granted = self.canRecord
            self.permissionRequest?.resume(returning: granted)
            self.permissionRequest = nil
            if !granted { self.permissionLost() }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard (error as? CLError)?.code == .denied else { return }
        Task { @MainActor [weak self] in self?.permissionLost() }
    }
}
