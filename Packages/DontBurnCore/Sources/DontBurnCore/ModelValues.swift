import Foundation

// What the models of every version store by a raw value, and the date that
// stands for none. A raw value is permanent once sync goes live.

/// The defaults the models share.
enum ModelDefaults {
    /// The instant a date gets before it is set, so no default reads the clock.
    static let unsetDate = Date(timeIntervalSinceReferenceDate: 0)
}

/// The palette of six workspace colors. The raw value is the stored key.
public enum WorkspaceColor: String, CaseIterable, Sendable {
    /// Key `a`.
    case teal = "a"
    /// Key `b`.
    case orange = "b"
    /// Key `c`.
    case indigo = "c"
    /// Key `d`.
    case raspberry = "d"
    /// Key `e`.
    case ochre = "e"
    /// Key `f`.
    case slate = "f"
}

/// Where a block is in its life.
public enum TimeBlockState: String, CaseIterable, Sendable {
    /// Not started yet.
    case planned
    /// Its time is being tracked now.
    case running
    /// Finished.
    case done
    /// Dropped without being finished.
    case cancelled
    /// Not started, but meetings took all of its time, so no reader of the
    /// plan shows it. It comes back with the time it remembers once they go,
    /// see ``DayPlanner/makeRoom(for:now:)``. Since version 15. A build that
    /// does not know it reads it as planned through `state`, but its stored
    /// value never matches a planned block.
    case hidden
}

/// What a time entry was spent on.
public enum TimeEntryKind: String, CaseIterable, Sendable {
    /// Work on a task.
    case work
    /// A break.
    case `break`
    /// A meeting.
    case meeting
}

/// How a time entry came about.
public enum TimeEntrySource: String, CaseIterable, Sendable {
    /// Tracked by the timer.
    case timer
    /// Typed in by hand.
    case manual
    /// Taken from a calendar event.
    case calendar
}

/// Where time off came from. The raw value is stored.
public enum TimeOffSource: String, CaseIterable, Sendable {
    /// An Out of office entry of a calendar.
    case calendar
    /// Taken by hand.
    case manual
}
