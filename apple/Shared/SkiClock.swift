import SwiftUI

/// Tijd van de opname zonder pauzes. Staat stil zolang de skidag op pauze staat.
public enum SkiClock {
    /// Zelfde notatie als de lopende teller van iOS: 0:25, 12:07 en 1:16:00.
    public static func text(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        let tail = String(format: "%02d", rest)
        return hours > 0 ? "\(hours):" + String(format: "%02d", minutes) + ":" + tail : "\(minutes):" + tail
    }

    public static func timer(from start: Date, pausedAt: Date?) -> Text {
        guard let pausedAt else { return Text(start, style: .timer) }
        return Text(verbatim: text(pausedAt.timeIntervalSince(start)))
    }
}
