import Foundation
import SwiftData

// "Not going": a meeting he will not attend, marked in the app alone. It
// answers no invitation and writes nothing to the calendar, and the mark
// never leaves this Mac. A marked meeting is free time, see ``MeetingDay``.

/// A change to whether he goes to a meeting, kept only on this Mac.
public enum Attendance: Hashable, Sendable {
    /// "Not going": this occurrence is free time.
    case notGoing
    /// "Not going to any": every occurrence of a repeating meeting is free
    /// time, past, today and later.
    case notGoingToAny
    /// "Going after all": every mark that skips the meeting goes, its
    /// occurrence's and its series', so a skipped series comes back whole.
    case goingAfterAll
}

/// Which meetings he is not going to, as the "Not going" marks of this Mac
/// say, see ``SkippedMeeting``.
///
/// An occurrence's mark skips the meeting whose ``CalendarEvent/key`` it
/// holds, which stays when the meeting moves. A series mark skips every
/// occurrence whose ``CalendarEvent/seriesKey`` it holds. Marks read as a
/// set, so two of one meeting skip it once, and a mark whose meeting is gone
/// matches nothing. A meeting with no key is never skipped.
///
/// Tracked wins: an occurrence that a meeting entry or a meeting slot carries
/// is never skipped, whatever the marks say, so one meeting is never both
/// tracked and skipped.
public struct MeetingSkips: Hashable, Sendable {
    private let keys: Set<String>
    private let seriesKeys: Set<String>
    private let tracked: Set<String>

    /// No mark, as without the local store: nothing is skipped.
    public init() {
        keys = []
        seriesKeys = []
        tracked = []
    }

    /// The marks of `marks`, with `tracked` the keys of the meetings that
    /// are tracked, which no mark skips.
    public init(_ marks: [SkippedMeeting], tracked: Set<String> = []) {
        keys = Set(marks.filter { !$0.isSeries }.map(\.key)).subtracting([""])
        seriesKeys = Set(marks.filter(\.isSeries).map(\.key)).subtracting([""])
        self.tracked = tracked
    }

    /// The marks kept in `local`, a context of the local store, with the
    /// meetings of `events` they name that a meeting entry or a meeting slot
    /// in `synced` carries as tracked. With no `synced`, none is.
    public init(marksIn local: ModelContext, for events: [CalendarEvent], trackedIn synced: ModelContext?) throws {
        let marks = try local.fetch(FetchDescriptor<SkippedMeeting>())
        let marked = MeetingSkips(marks)
        guard let synced else {
            self = marked
            return
        }
        let tracked = try TimerEngine(context: synced).trackedKeys(of: events.filter(marked.isMarked))
        self.init(marks, tracked: tracked)
    }

    /// Whether a mark names `meeting`, by its key or its series key, tracked or not.
    public func isMarked(_ meeting: CalendarEvent) -> Bool {
        keys.contains(meeting.key) || meeting.seriesKey.map(seriesKeys.contains) == true
    }

    /// Whether `meeting` is skipped: a mark names it, and it is not tracked.
    public func skips(_ meeting: CalendarEvent) -> Bool {
        !meeting.key.isEmpty && !tracked.contains(meeting.key) && isMarked(meeting)
    }
}

public extension Attendance {
    /// Keeps this change for `meeting` in `context`, a context of the local
    /// store, and saves: a mark of its occurrence, a mark of its series, or
    /// every mark that names it gone. When the save fails, nothing changes.
    ///
    /// "Not going" on a meeting with no key, and "Not going to any" on one
    /// that does not repeat, change nothing. Nothing reaches the calendar.
    func apply(to meeting: CalendarEvent, in context: ModelContext) throws {
        switch self {
        case .notGoing:
            guard !meeting.key.isEmpty else { return }
            context.insert(SkippedMeeting(key: meeting.key, isSeries: false))
        case .notGoingToAny:
            guard let series = meeting.seriesKey, !series.isEmpty else { return }
            context.insert(SkippedMeeting(key: series, isSeries: true))
        case .goingAfterAll:
            let key = meeting.key
            let series = meeting.seriesKey ?? ""
            for mark in try context.fetch(FetchDescriptor<SkippedMeeting>(predicate: #Predicate {
                ($0.key == key && !$0.isSeries) || ($0.key == series && $0.isSeries)
            })) {
                context.delete(mark)
            }
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
