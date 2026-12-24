import Foundation
import HealthKit

/// Hartslag in een tijdvak van een halve minuut. `t` is in milliseconden, net als bij `TrackPoint`.
struct HeartSample: Equatable, Sendable, Identifiable {
    var id: Double { t }
    let t: Double
    let bpm: Double
    let high: Double

    var date: Date { Date(timeIntervalSince1970: t / 1000) }
}

/// Wat Apple Gezondheid over één skidag weet. Blijft in het geheugen en komt niet in het dagbestand.
struct HealthDay: Equatable, Sendable {
    let heart: [HeartSample]
    let kilocalories: Double?

    var isEmpty: Bool { heart.isEmpty && kilocalories == nil }
}

/// Leest hartslag en actief verbruik uit Apple Gezondheid. Alleen de Watch-app schrijft, en alleen je skitraining.
enum AppleHealth {
    private static let store = HKHealthStore()
    private static var heartRate: HKQuantityType { HKQuantityType(.heartRate) }
    private static var activeEnergy: HKQuantityType { HKQuantityType(.activeEnergyBurned) }
    private static var beatsPerMinute: HKUnit { HKUnit.count().unitDivided(by: .minute()) }
    private static var readTypes: Set<HKObjectType> { [heartRate, activeEnergy] }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Of iOS het toestemmingsscherm nog moet tonen. Of iemand lezen weigert, vertelt iOS bewust niet.
    static func needsPermission() async throws -> Bool {
        let store = store, share = shareTypes, read = readTypes
        return try await withCheckedThrowingContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: share, read: read) { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status == .shouldRequest)
                }
            }
        }
    }

    static func requestPermission() async throws {
        try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    static func requestWorkoutPermission() async throws {
        try await store.requestAuthorization(toShare: shareTypes.union([HKObjectType.workoutType()]), read: readTypes)
    }

    static var maySaveWorkouts: Bool {
        store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    static func startWatchWorkout() async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .downhillSkiing
        configuration.locationType = .outdoor
        try await store.startWatchApp(toHandle: configuration)
    }

    static func load(from start: Date, to end: Date) async throws -> HealthDay {
        guard end > start else { return HealthDay(heart: [], kilocalories: nil) }
        return HealthDay(heart: try await heart(from: start, to: end), kilocalories: try await energy(from: start, to: end))
    }

    private static func heart(from start: Date, to end: Date) async throws -> [HeartSample] {
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: heartRate, predicate: range(start, end)),
            options: [.discreteAverage, .discreteMax],
            anchorDate: start,
            intervalComponents: DateComponents(second: 30)
        )
        let unit = beatsPerMinute
        do {
            return try await query.result(for: store).statistics().compactMap { part in
                guard let average = part.averageQuantity()?.doubleValue(for: unit), average > 0 else { return nil }
                let middle = (part.startDate.timeIntervalSince1970 + part.endDate.timeIntervalSince1970) / 2
                return HeartSample(t: middle * 1000, bpm: average,
                                   high: part.maximumQuantity()?.doubleValue(for: unit) ?? average)
            }.sorted { $0.t < $1.t }
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }

    /// iOS telt metingen van iPhone en Watch over dezelfde tijd niet dubbel.
    private static func energy(from start: Date, to end: Date) async throws -> Double? {
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: activeEnergy, predicate: range(start, end)),
            options: .cumulativeSum
        )
        do {
            return try await query.result(for: store)?.sumQuantity()?.doubleValue(for: .kilocalorie())
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    private static func range(_ start: Date, _ end: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
    }

    // De schermtest vult de lege simulator met fictieve metingen. In een releasebuild bestaat dit niet.
    #if DEBUG
    private static var usesDemoData: Bool { UserDefaults.standard.bool(forKey: "gezondheidProef") }
    private static var shareTypes: Set<HKSampleType> { usesDemoData ? [heartRate, activeEnergy] : [] }

    static func addDemoData(from start: Date, to end: Date) async throws {
        guard usesDemoData else { return }
        var samples: [HKObject] = []
        var date = start
        while date < end {
            let minute = date.timeIntervalSince(start) / 60
            let bpm = 118 + 34 * sin(minute / 9)
            samples.append(HKQuantitySample(type: heartRate, quantity: HKQuantity(unit: beatsPerMinute, doubleValue: bpm),
                                            start: date, end: date))
            samples.append(HKQuantitySample(type: activeEnergy, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 5),
                                            start: date, end: date.addingTimeInterval(60)))
            date.addTimeInterval(60)
        }
        try await store.save(samples)
    }
    #else
    private static var shareTypes: Set<HKSampleType> { [] }
    #endif
}
