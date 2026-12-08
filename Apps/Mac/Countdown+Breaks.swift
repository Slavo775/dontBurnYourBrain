import DontBurnCore
import Foundation

/// Keeping the latest break with nothing running and the last break length across launches.
extension Countdown {
    static let breakMinutesKey = "break.lastMinutes"
    private static let idleBreakStartKey = "break.idle.start"
    private static let idleBreakEndKey = "break.idle.end"

    /// The latest break with nothing running kept in `defaults`, or `nil` when
    /// none is kept or what is kept is damaged.
    static func storedIdleBreak(in defaults: UserDefaults) -> IdleBreak? {
        guard let start = defaults.object(forKey: idleBreakStartKey) as? Date,
              let end = defaults.object(forKey: idleBreakEndKey) as? Date
        else { return nil }
        return IdleBreak(start: start, end: end)
    }

    /// Keeps the latest break with nothing running and the last break length
    /// in the defaults, writing only what changed.
    func saveBreaks() {
        guard let defaults else { return }
        if TimerEngine.breakLength(remembered: defaults.integer(forKey: Self.breakMinutesKey)) != breakMinutes {
            defaults.set(breakMinutes, forKey: Self.breakMinutesKey)
        }
        // Against the raw values, so a damaged pair is removed and a kept one is not written again.
        for (key, date) in [(Self.idleBreakStartKey, idleBreak?.start), (Self.idleBreakEndKey, idleBreak?.end)] {
            let stored = defaults.object(forKey: key)
            let isKept = date.map { stored as? Date == $0 } ?? (stored == nil)
            if !isKept {
                defaults.set(date, forKey: key)
            }
        }
    }
}
