@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: time off, read in Prague on Monday 7 December 2026 unless a test
// says otherwise, on the sample workspaces of ``Desk``, with the Acme
// calendar in Acme and the Globex calendar in Globex. Every title is invented.

extension Desk {
    /// Both sample calendars counted, each in the desk's own workspace.
    var calendars: CalendarChoices {
        counting((acmeTeam, acme.id), (globexProjects, globex.id))
    }

    /// A planner of time off on the desk's store.
    var timeOff: TimeOffPlanner {
        TimeOffPlanner(context: context)
    }

    /// The meetings of the Prague day that holds `date`, Monday unless said,
    /// among `events`, counted by `choices`, the desk's calendars unless said.
    func day(
        _ events: [CalendarEvent] = [], on date: Date = monday(12), choices: CalendarChoices? = nil,
    ) -> MeetingDay {
        MeetingDay(date, in: prague, events: events, choices: choices ?? calendars)
    }

    /// The time off of ``day(_:on:choices:)``, read from the desk's store.
    func offDay(
        _ events: [CalendarEvent] = [], on date: Date = monday(12), choices: CalendarChoices? = nil,
    ) throws -> TimeOffDay {
        try TimeOffDay(day(events, on: date, choices: choices), in: context)
    }

    /// Every stored time off record.
    func records() throws -> [TimeOff] {
        try context.fetch(FetchDescriptor<TimeOff>(sortBy: [SortDescriptor(\.start)]))
    }
}

/// An Out of office entry, known by its title, in `calendarID`, the Acme
/// calendar unless said, from `start` to `end`. Its id and key are `key`.
func outOfOffice(
    _ start: Date, _ end: Date, in calendarID: String = acmeTeam, title: String = "Out of office",
    key: String = "ooo-1", isAllDay: Bool = false,
) -> CalendarEvent {
    CalendarEvent(
        id: key, calendarID: calendarID, title: title, start: start, end: end, isAllDay: isAllDay,
        answer: .notAnInvitation, hasOtherAttendees: false,
    )
}

/// Each mark of `day` as `workspace source start–end`, with `*` when he
/// worked anyway, the workspace named from `desk` and the times on Prague's clock.
func markLines(_ day: TimeOffDay, _ desk: Desk) -> [String] {
    let names = [desk.acme.id: "Acme", desk.globex.id: "Globex", desk.personal.id: "Personal"]
    return day.marks.map { mark in
        let name = mark.workspaceID.map { names[$0] ?? "?" } ?? "all"
        let worked = mark.isWorkedAnyway ? " *" : ""
        return "\(name) \(mark.source) \(onClock(mark.interval.start))–\(onClock(mark.interval.end))\(worked)"
    }
}

/// `date` on Prague's clock as `day hour:minute`, such as `7 13:00`.
func onClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.day, .hour, .minute], from: date)
    return String(format: "%ld %ld:%02ld", parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
}

/// Each stored record as `workspace source start–end key`, with `*` when he
/// worked anyway, read as ``markLines(_:_:)`` names them, sorted, since
/// records that start together come in no set order.
func recordLines(_ desk: Desk) throws -> [String] {
    let names = [desk.acme.id: "Acme", desk.globex.id: "Globex", desk.personal.id: "Personal"]
    return try desk.records().map { record in
        let name = record.workspaceID.map { names[$0] ?? "?" } ?? "all"
        let worked = record.isWorkedAnyway ? " *" : ""
        let key = record.calendarEventKey ?? "-"
        return "\(name) \(record.source) \(onClock(record.start))–\(onClock(record.end)) \(key)\(worked)"
    }
    .sorted()
}

/// The one mark of `day`.
func onlyMark(_ day: TimeOffDay) throws -> TimeOffMark {
    try #require(day.marks.count == 1)
    return try #require(day.marks.first)
}

/// The one mark of `day` that an Out of office entry makes.
func entryMark(_ day: TimeOffDay) throws -> TimeOffMark {
    try #require(day.marks.count { $0.source == .calendar } == 1)
    return try #require(day.marks.first { $0.source == .calendar })
}
