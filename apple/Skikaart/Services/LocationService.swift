import CoreLocation
import Foundation
import Observation

/// Beheert de eenmalige locatievraag ("Toon mijn locatie") en de blauwe stip op de kaart.
@MainActor
@Observable
public final class LocationService: NSObject {
    public private(set) var authorizationStatus: CLAuthorizationStatus
    private(set) var lastFix: CLLocation?
    public var lastCoordinate: CLLocationCoordinate2D? {
        guard showsUserLocation, let lastFix, Self.usable(lastFix) else { return nil }
        return lastFix.coordinate
    }

    nonisolated static func usable(_ fix: CLLocation) -> Bool {
        CLLocationCoordinate2DIsValid(fix.coordinate) && (0...100).contains(fix.horizontalAccuracy) && (-5..<30).contains(-fix.timestamp.timeIntervalSinceNow)
    }
    public var showsUserLocation: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    private let manager = CLLocationManager()
    private var timeout: Task<Void, Never>?
    private var pendingContinuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    public override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    public func requestCurrentLocation() async -> CLLocationCoordinate2D? {
        let status = manager.authorizationStatus
        authorizationStatus = status
        if status == .denied || status == .restricted {
            return nil
        }
        if showsUserLocation, let loc = manager.location, Self.usable(loc) {
            lastFix = loc
            return loc.coordinate
        }
        return await withCheckedContinuation { continuation in
            timeout?.cancel()
            pendingContinuation?.resume(returning: nil)
            pendingContinuation = continuation
            // De wachttijd geldt voor de GPS-meting, niet voor het lezen van de toestemmingsvraag.
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            } else {
                measure()
            }
        }
    }

    private func measure() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.manager.stopUpdatingLocation()
            self?.finishPending(with: nil)
        }
        manager.requestLocation()
    }

    private func finishPending(with fix: CLLocation?) {
        timeout?.cancel()
        timeout = nil
        lastFix = fix
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(returning: lastCoordinate)
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                if self.pendingContinuation != nil { self.measure() }
            } else if status == .denied || status == .restricted {
                self.finishPending(with: nil)
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coord = locations.last(where: Self.usable)
        Task { @MainActor in
            self.finishPending(with: coord)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finishPending(with: nil)
        }
    }
}
