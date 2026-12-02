import CoreLocation
import Foundation
import Observation

/// Beheert de eenmalige locatievraag ("Toon mijn locatie") en de blauwe stip op de kaart.
@MainActor
@Observable
public final class LocationService: NSObject {
    public private(set) var authorizationStatus: CLAuthorizationStatus
    public private(set) var lastCoordinate: CLLocationCoordinate2D?
    public var showsUserLocation: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    private let manager = CLLocationManager()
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
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            // Wacht kort op gebruikerskeuze; locatie-update of statuswijziging volgt via delegate.
        }
        if let loc = manager.location, abs(loc.timestamp.timeIntervalSinceNow) < 30 {
            lastCoordinate = loc.coordinate
            return loc.coordinate
        }
        return await withCheckedContinuation { continuation in
            if let old = pendingContinuation {
                old.resume(returning: nil)
            }
            pendingContinuation = continuation
            manager.requestLocation()
        }
    }

    private func finishPending(with coordinate: CLLocationCoordinate2D?) {
        if let coordinate {
            lastCoordinate = coordinate
        }
        if let cont = pendingContinuation {
            pendingContinuation = nil
            cont.resume(returning: coordinate)
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                if self.pendingContinuation != nil {
                    self.manager.requestLocation()
                }
            } else if status == .denied || status == .restricted {
                self.finishPending(with: nil)
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coord = locations.last?.coordinate
        Task { @MainActor in
            self.finishPending(with: coord)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finishPending(with: self.lastCoordinate)
        }
    }
}
