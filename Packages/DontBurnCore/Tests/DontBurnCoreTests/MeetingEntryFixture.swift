@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: meetings that become meeting entries. Times are minutes after
// nine, as in the timer's tests, and a day's meetings are read in Prague.
// Every title is invented.

/// A meeting titled `title` of `calendarID`, the Acme calendar unless said
/// otherwise, from `start` to `end` minutes after nine. Its id is its title,
/// and its key is `key`, or its id without one.
func meetingEvent(
    _ start: Double, _ end: Double, title: String = "Design review", in calendarID: String = acmeTeam,
    key: String? = nil,
) -> CalendarEvent {
    CalendarEvent(id: title, key: key, calendarID: calendarID, title: title, start: at(start), end: at(end))
}

/// The meetings of the day that holds nine in Prague among `events`, counted by `choices`.
func dayOfNine(_ events: [CalendarEvent], choices: CalendarChoices = bothCounted) -> MeetingDay {
    MeetingDay(nine, in: prague, events: events, choices: choices)
}

/// A desk whose Acme runs a block of `minutes` from `start` minutes after nine, with no rhythm.
func acmeBlock(from start: Double = 0, minutes: Int = 120) throws -> Desk {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: minutes, rhythm: .none, at: at(start))
    return desk
}

/// Every entry that carries `meeting`'s key, earliest first.
func entries(carrying meeting: CalendarEvent, in context: ModelContext) throws -> [TimeEntry] {
    try entries(context).filter { $0.calendarEventKey == meeting.key }
}

/// Checks that exactly `count` entries carry `meeting`, each made from it:
/// the kind meeting, the source calendar and its title as the note.
func expectMade(
    from meeting: CalendarEvent, count: Int, in context: ModelContext,
    sourceLocation: SourceLocation = #_sourceLocation,
) throws {
    let made = try entries(carrying: meeting, in: context)
    #expect(made.count == count, sourceLocation: sourceLocation)
    for entry in made {
        #expect(entry.kind == .meeting, sourceLocation: sourceLocation)
        #expect(entry.source == .calendar, sourceLocation: sourceLocation)
        #expect(entry.note == meeting.title, sourceLocation: sourceLocation)
    }
}

/// Checks the interval rules every history keeps, also with a meeting entry
/// of another workspace inside a block: at most one running entry, which is
/// in the running block, no end before its start, and no overlap.
func expectIntervalsKeepRules(_ context: ModelContext, sourceLocation: SourceLocation = #_sourceLocation) throws {
    let all = try entries(context)
    let open = all.filter { $0.end == nil }
    #expect(open.count <= 1, "more than one running entry", sourceLocation: sourceLocation)
    for entry in open {
        #expect(entry.block?.state == .running, "a running entry outside a block", sourceLocation: sourceLocation)
    }
    for entry in all {
        #expect((entry.end ?? entry.start) >= entry.start, "an end before its start", sourceLocation: sourceLocation)
    }
    for (earlier, later) in zip(all, all.dropFirst()) {
        #expect((earlier.end ?? .distantFuture) <= later.start, "entries overlap", sourceLocation: sourceLocation)
    }
}

/// Whether each entry, earliest first, lies inside a block.
func inBlock(_ context: ModelContext) throws -> [Bool] {
    try entries(context).map { $0.block != nil }
}
