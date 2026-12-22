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
        if track.isRecording, !track.isPaused, let fix = track.latestFix, (-5...60).contains(now.timeIntervalSince(fix)),
           let point = track.livePoints.last {
            return FamilyProximity(lon: point.lon, lat: point.lat)
        }
        guard let coord = location.lastCoordinate else { return nil }
        return FamilyProximity(lon: coord.longitude, lat: coord.latitude)
    }
}

extension FamilyMeet {
    func scheduled(calendar: Calendar = .current) -> Date? {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: createdAt)
    }

    /// Gebruik de duur van de berekende pisteroute, afgerond zoals in de routeplanner.
    func arrival(at now: Date, minutes: Int, calendar: Calendar = .current) -> (time: Date, margin: Int)? {
        guard minutes > 0, let scheduled = scheduled(calendar: calendar),
              calendar.isDate(now, inSameDayAs: scheduled),
              let departure = calendar.dateInterval(of: .minute, for: now)?.start,
              let arrival = calendar.date(byAdding: .minute, value: minutes, to: departure) else { return nil }
        return (arrival, Int(scheduled.timeIntervalSince(arrival) / 60))
    }
}

/// Eén melding per toegezegd lid per afspraak, uitsluitend tijdens deze appsessie.
struct FamilyArrivalAlerts {
    private(set) var meetingID: String?
    private var notified = Set<String>()

    mutating func listen(to id: String?) {
        guard meetingID != id else { return }
        meetingID = id
        notified.removeAll()
    }

    mutating func arrivals(in state: FamilyState, now: Date) -> [String] {
        guard let meetingID else { return [] }
        guard let meet = state.meet, meet.meetingId == meetingID,
              let scheduled = meet.scheduled(), Calendar.current.isDate(now, inSameDayAs: scheduled),
              now <= scheduled.addingTimeInterval(30 * 60) else {
            listen(to: nil)
            return []
        }
        let origin = FamilyProximity(lon: meet.lon, lat: meet.lat)
        var names: [String] = []
        for member in state.members where member.id != state.you {
            guard meet.coming?.contains(member.id) == true,
                  let pos = FamilyProximity.fresh(member.pos, at: now), pos.ts >= meet.ts,
                  let accuracy = pos.acc, accuracy <= 50,
                  let distance = origin.relative(lon: pos.lon, lat: pos.lat), distance.meters <= 200,
                  notified.insert(member.id).inserted else { continue }
            names.append(member.name)
        }
        return names
    }
}
