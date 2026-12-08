@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #131: Today's hatched hours of time off and History's notes of it,
// read on Monday 7 December 2026 at 10:30 in Prague, on the sample
// workspaces of ``Desk``, with the fixtures of DayOffTests.swift.

// MARK: - Today's hatched hours

/// Today's timeline at 10:30 with `events` in the desk's calendars.
private func timeline(_ desk: Desk, _ events: [CalendarEvent]) throws -> DayTimeline {
    try DayTimeline(
        day: halfPastTen, entries: [], meetings: desk.day(events, on: halfPastTen), choices: desk.calendars,
        in: desk.context, now: halfPastTen, calendar: prague,
    )
}

/// Each of Today's hatched hours as `workspace start–end` on Prague's clock.
private func offLines(_ timeline: DayTimeline) -> [String] {
    timeline.offHours.map { "\($0.workspace?.name ?? "every") \(onClock($0.start))–\(onClock($0.end))" }
}

@Test func `a part-day Out of office is hatched on Today for its own hours, and is never an item`() throws {
    let desk = try Desk()
    let planning = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects)
    let events = [
        outOfOffice(monday(9), monday(11), in: globexProjects, key: "morning"),
        outOfOffice(monday(11), monday(13), in: globexProjects, key: "late morning"),
        outOfOffice(monday(15), monday(16), in: globexProjects, key: "afternoon"), planning,
    ]
    let today = try timeline(desk, events)

    #expect(offLines(today) == ["Globex 7 9:00–7 13:00", "Globex 7 15:00–7 16:00"])
    #expect(today.items.count == 1)
    let item = try #require(today.items.first)
    #expect(!item.isCounted)
    #expect(!item.isNotTracked)
    #expect(today.ahead(of: halfPastTen).count == 1)
}

@Test func `time off all day has its band alone, and time off worked anyway is not hatched`() throws {
    let desk = try Desk()
    let morningOff = outOfOffice(monday(9), monday(13), in: globexProjects)
    let planning = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects)

    #expect(try timeline(desk, [globexAllDay, planning]).offHours.isEmpty)
    #expect(try timeline(desk, [outOfOffice(monday(8), monday(18), in: globexProjects), planning]).offHours.isEmpty)
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: desk.personal)
    #expect(try timeline(desk, [planning]).offHours.isEmpty)

    let mark = try #require(dayOff(desk, [morningOff]).marksWorkedAnyway(byStarting: desk.globex.id).first)
    try desk.timeOff.markWorkedAnyway(mark)
    let worked = try timeline(desk, [morningOff, planning])
    #expect(worked.offHours.isEmpty)
    #expect(worked.items.first?.isCounted == true)
}

@Test func `with no calendar, Today has no hatched hours`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let today = try DayTimeline(
        day: halfPastTen, entries: [], meetings: nil, choices: desk.calendars, in: desk.context, now: halfPastTen,
        calendar: prague,
    )

    #expect(today.offHours.isEmpty)
}

// MARK: - History's notes

@Test func `history notes each workspace's time off by its hours, all day or not, and if he worked anyway`() throws {
    let desk = try Desk()
    let events = [
        outOfOffice(monday(9), monday(11), in: globexProjects, key: "morning"),
        outOfOffice(monday(10), monday(13), in: globexProjects, key: "late morning"),
        outOfOffice(monday(15), monday(16), in: globexProjects, key: "afternoon"), acmeAllDay,
    ]
    let day = try desk.offDay(events, on: halfPastTen)
    try desk.timeOff.markWorkedAnyway(#require(day.marks.first { $0.calendarEventKey == "afternoon" }))
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let notes = try desk.offDay(events, on: halfPastTen).notes()

    let byWorkspace = Dictionary(uniqueKeysWithValues: notes.map { ($0.workspaceID, $0) })
    #expect(notes.count == 3)
    let globex = try #require(byWorkspace[desk.globex.id] ?? nil)
    #expect(!globex.isAllDay)
    #expect(globex.isWorkedAnyway)
    #expect(globex.times == [stretch(monday(9), monday(13)), stretch(monday(15), monday(16))])
    let acme = try #require(byWorkspace[desk.acme.id] ?? nil)
    #expect(acme.isAllDay)
    #expect(!acme.isWorkedAnyway)
    #expect(acme.times == [stretch(monday(0), local(12, 8))])
    let everyone = try #require(byWorkspace[nil] ?? nil)
    #expect(everyone.isAllDay)
    #expect(everyone.times == [stretch(monday(0), local(12, 8))])
}

@Test func `history notes only the part of an entry over several days that lies in each day`() throws {
    let desk = try Desk()
    let trip = outOfOffice(monday(13), local(12, 9, 11))
    let notes = try [monday(12), local(12, 8, 12), local(12, 9, 12)].map { try desk.offDay([trip], on: $0).notes() }

    #expect(notes.map { $0.map(\.times) } == [
        [[stretch(monday(13), local(12, 8))]],
        [[stretch(local(12, 8), local(12, 9))]],
        [[stretch(local(12, 9), local(12, 9, 11))]],
    ])
    #expect(notes.map { $0.map(\.isAllDay) } == [[false], [true], [false]])
}

@Test(arguments: [(3, 23), (10, 25), (12, 7)])
func `a range splits into days from midnight to midnight, the days the clocks change too`(month: Int, date: Int) {
    let start = local(month, date, 15)
    let days = MeetingDay.days(
        in: DateInterval(start: start, end: local(month, date + 7)), calendar: prague, events: [globexAllDay],
        choices: counting((globexProjects, UUID())),
    )

    #expect(days.count == 7)
    #expect(days.first?.bounds.start == local(month, date))
    #expect(days.last?.bounds.end == local(month, date + 7))
    #expect(zip(days, days.dropFirst()).allSatisfy { $0.bounds.end == $1.bounds.start })
    #expect(days.filter { !$0.outOfOffice.isEmpty }.map(\.bounds.start) == (month == 12 ? [monday(0)] : []))
}
