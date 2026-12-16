import Foundation
import CoreLocation

struct FamilyProximity {
    let lon: Double
    let lat: Double

    static func fresh(_ position: FamilyPosition?, at now: Date) -> FamilyPosition? {
        guard let position, (-5..<180).contains(now.timeIntervalSince1970 - position.ts / 1000),
              (-180...180).contains(position.lon), (-90...90).contains(position.lat),
              position.acc.map({ (0...100).contains($0) }) ?? true else { return nil }
        return position
    }

    /// Hemelsbrede afstand en initiële kompasrichting, los van de oriëntatie van het horloge.
    func relative(lon targetLon: Double, lat targetLat: Double) -> WatchSkiDay.Relative? {
        guard (-180...180).contains(lon), (-90...90).contains(lat),
              (-180...180).contains(targetLon), (-90...90).contains(targetLat) else { return nil }
        let start = CLLocation(latitude: lat, longitude: lon)
        let end = CLLocation(latitude: targetLat, longitude: targetLon)
        let meters = Int(start.distance(from: end).rounded())
        let degrees = Double.pi / 180
        let a = lat * degrees, b = targetLat * degrees, delta = (targetLon - lon) * degrees
        let y = sin(delta) * cos(b)
        let x = cos(a) * sin(b) - sin(a) * cos(b) * cos(delta)
        let index = (Int((atan2(y, x) / degrees / 45).rounded()) + 8) % 8
        let directions = ["N", "NO", "O", "ZO", "Z", "ZW", "W", "NW"]
        return .init(meters: meters, direction: meters < 25 ? "" : directions[index])
    }
}

extension AppModel {
    func familyOrigin(at now: Date) -> FamilyProximity? {
        if track.isRecording, let fix = track.latestFix, (-5...60).contains(now.timeIntervalSince(fix)),
           let point = track.livePoints.last {
            return FamilyProximity(lon: point.lon, lat: point.lat)
        }
        guard let coord = location.lastCoordinate else { return nil }
        return FamilyProximity(lon: coord.longitude, lat: coord.latitude)
    }
}
