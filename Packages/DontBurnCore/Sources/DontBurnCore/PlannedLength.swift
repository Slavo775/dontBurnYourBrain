import Foundation
import SwiftData

/// How long a planned block runs when it starts at a moment: the rule
/// ``TimerEngine/start(planned:at:)`` follows, and every offer of the block shows.
///
/// A block that starts late, strictly after its planned start and strictly
/// before its planned end, after a pause of more than ``pauseLimit``, runs
/// only until its planned end, as the time lost before it was the user's
/// own: from the start to the planned end, rounded up to a whole minute. In
/// every other case it keeps its planned length from the start: on time,
/// early, missed, and straight after work, such as a switch from a running
/// block or after a block that ran over. The pause is the time since
/// ``lastWorked(before:in:)``. Once started, nothing shortens it again.
public struct PlannedLength: Equatable, Sendable {
    /// The longest pause before a late start that keeps the planned length.
    /// A longer one ends the block at its planned end. Fixed, with no setting.
    public static let pauseLimit: TimeInterval = 30 * 60

    /// When the block starts.
    public let start: Date
    /// How long it runs from ``start``, in minutes.
    public let minutes: Int
    /// Its planned length, in minutes.
    public let plannedMinutes: Int

    /// The length of a block planned from `plannedStart` for `plannedMinutes`
    /// that starts at `start`, with work last going on at `lastWorked`, or
    /// `nil` for none within the ``pauseLimit`` before it.
    public init(plannedStart: Date, plannedMinutes: Int, startingAt start: Date, lastWorked: Date?) {
        let plannedEnd = plannedStart.addingTimeInterval(TimeInterval(plannedMinutes) * 60)
        let endsAtPlan = plannedStart < start && start < plannedEnd && Self.isLongPause(since: lastWorked, at: start)
        self.start = start
        self.plannedMinutes = plannedMinutes
        minutes = endsAtPlan ? Int((plannedEnd.timeIntervalSince(start) / 60).rounded(.up)) : plannedMinutes
    }

    /// When the block ends, with no pause inside it: ``start`` plus ``minutes``.
    public var end: Date {
        start.addingTimeInterval(TimeInterval(minutes) * 60)
    }

    /// Whether it runs less than planned, as it ends at its planned end.
    public var isShortened: Bool {
        minutes < plannedMinutes
    }

    /// Whether the time from `lastWorked` to `moment` is a pause longer than
    /// ``pauseLimit``, as it is with no work at all, `nil`.
    static func isLongPause(since lastWorked: Date?, at moment: Date) -> Bool {
        lastWorked.map { moment.timeIntervalSince($0) > pauseLimit } ?? true
    }

    /// When work last went on before `moment`, read from `context`, as far as
    /// a pause counts: the latest end among the work and meeting entries, of
    /// any source, workspace and day, that began before `moment` and ended
    /// at most ``pauseLimit`` before it, or `moment` for one still open. One
    /// that ends after `moment` gives its end, so there is no pause. `nil`
    /// when none did, so the pause before `moment` is longer than the limit.
    /// A break, a paused block and time with nothing running are pause, and
    /// so is a meeting that was never added as an entry.
    public static func lastWorked(before moment: Date, in context: ModelContext) throws -> Date? {
        let work = TimeEntryKind.work.rawValue
        let meeting = TimeEntryKind.meeting.rawValue
        let since = moment.addingTimeInterval(-pauseLimit)
        // An entry the caller closed but did not save matches either way, open or ended in the window.
        let entries = try context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { entry in
            if let end = entry.end {
                (entry.kindRaw == work || entry.kindRaw == meeting) && entry.start < moment && end >= since
            } else {
                (entry.kindRaw == work || entry.kindRaw == meeting) && entry.start < moment
            }
        }))
        return entries.map { $0.end ?? moment }.max()
    }
}
