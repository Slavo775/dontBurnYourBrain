@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #206: Proposed's group "Meetings" offers each meeting that counts, is
// over, was not added, is not marked "Not going", lies in no time off and
// starts within Proposed's 14 days, until he adds or dismisses it. Read in
// Prague at noon on Monday 7 December 2026, so the window runs from Tuesday
// 24 November to the end of that Monday. Every title is invented.

/// Noon on Monday 7 December 2026 in Prague, the moment Proposed is read at.
private let noon = monday(12)

/// The moment `days` days from Monday 7 December 2026, at `hour`:`minute` in Prague.
func dayFromMonday(_ days: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    prague.date(byAdding: .day, value: days, to: monday(hour, minute)) ?? .distantPast
}

/// A meeting titled `title` of `calendarID`, `days` from Monday at `hour`:`minute`,
/// lasting `minutes`, whose key is its title and day unless said.
func proposedMeeting(
    _ title: String, _ days: Int, at hour: Int, _ minute: Int = 0, minutes: Int = 60,
    in calendarID: String = acmeTeam, key: String? = nil, series: String? = nil,
) -> CalendarEvent {
    let start = dayFromMonday(days, hour, minute)
    return CalendarEvent(
        id: "\(title) \(days)", key: key, seriesKey: series, calendarID: calendarID, title: title, start: start,
        end: start.addingTimeInterval(TimeInterval(minutes * 60)),
    )
}

extension Desk {
    /// The days of `events` from 20 days before Monday to 3 days after it,
    /// wider than Proposed's window, read with `choices` and `skips`.
    func proposedDays(
        _ events: [CalendarEvent], choices: CalendarChoices? = nil, skips: MeetingSkips = MeetingSkips(),
    ) -> [MeetingDay] {
        let read = DateInterval(start: dayFromMonday(-20), end: dayFromMonday(3))
        return MeetingDay.days(in: read, calendar: prague, events: events, choices: choices ?? calendars, skips: skips)
    }

    /// Proposed's group at `now`, each meeting as `<days from Monday> <title> <workspace>`, newest day first.
    func proposedLines(
        _ days: [MeetingDay], log: AgentTimeLog = AgentTimeLog(), at now: Date = noon,
    ) throws -> [String] {
        let proposed = try ProposedMeetings(
            days, choices: days.first?.choices ?? calendars, log: log, in: context, now: now, calendar: prague,
            keepsTime: sampleKeepsTime,
        )
        return proposed.days.flatMap { day in
            day.meetings.map { meeting in
                let offset = prague.dateComponents([.day], from: monday(0), to: day.day).day ?? 99
                #expect(meeting.day == day.day)
                #expect(meeting.id == meeting.offer.meeting.key)
                return "\(offset) \(meeting.offer.meeting.title) \(meeting.offer.workspace?.name ?? "-")"
            }
        }
    }
}

// MARK: - What is offered

@Test func `a meeting that is over and not added waits on the day it starts, in its calendar's workspace`() throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Design review", -1, at: 10),
        proposedMeeting("Globex planning", -1, at: 14, in: globexProjects),
        proposedMeeting("Standup", 0, at: 9),
        proposedMeeting("Ended right now", 0, at: 11),
        proposedMeeting("Under way", 0, at: 11, 30),
        proposedMeeting("Later today", 0, at: 14),
        proposedMeeting("Tomorrow", 1, at: 10),
    ]

    #expect(try desk.proposedLines(desk.proposedDays(events)) == [
        "0 Standup Acme", "0 Ended right now Acme", "-1 Design review Acme", "-1 Globex planning Globex",
    ])
}

@Test func `the group's days come newest first, and its count is every meeting of them`() throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Retro", -7, at: 15), proposedMeeting("Review", -1, at: 10),
        proposedMeeting("Kickoff", -7, at: 9), proposedMeeting("Sync", -3, at: 9),
    ]

    let proposed = try ProposedMeetings(
        desk.proposedDays(events), choices: desk.calendars, log: AgentTimeLog(), in: desk.context, now: noon,
        calendar: prague, keepsTime: sampleKeepsTime,
    )

    #expect(proposed.days.map(\.day) == [dayFromMonday(-1), dayFromMonday(-3), dayFromMonday(-7)])
    #expect(proposed.days.last?.meetings.map(\.offer.meeting.title) == ["Kickoff", "Retro"])
    #expect(proposed.meetings.map(\.offer.meeting.title) == ["Review", "Sync", "Kickoff", "Retro"])
}

@Test func `with no calendar, none that counts or no days there is no group`() throws {
    let desk = try Desk()
    let events = [proposedMeeting("Design review", -1, at: 10), proposedMeeting("Sync", -2, at: 9, in: globexProjects)]
    let notCounted = CalendarChoices([
        CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: desk.acme.id),
        CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: desk.globex.id),
    ])

    #expect(try desk.proposedLines(desk.proposedDays([])).isEmpty)
    #expect(try desk.proposedLines(desk.proposedDays(events, choices: CalendarChoices([]))).isEmpty)
    #expect(try desk.proposedLines(desk.proposedDays(events, choices: notCounted)).isEmpty)
    #expect(try desk.proposedLines([]).isEmpty)
}

@Test func `a meeting with no key is never offered`() throws {
    let desk = try Desk()
    let keyless = CalendarEvent(
        id: "keyless", key: "", calendarID: acmeTeam, title: "Sync", start: dayFromMonday(-1, 10),
        end: dayFromMonday(-1, 11),
    )

    #expect(try desk.proposedLines(desk.proposedDays([keyless])).isEmpty)
}

// MARK: - Added, Not going and time off

@Test func `a meeting added in the day view leaves the group, and comes back once removed from tracked time`() throws {
    let desk = try Desk()
    let review = proposedMeeting("Design review", -1, at: 10)
    let sync = proposedMeeting("Sync", -2, at: 9)
    let days = desk.proposedDays([review, sync])
    #expect(try desk.proposedLines(days) == ["-1 Design review Acme", "-2 Sync Acme"])

    try desk.engine.take(review, in: desk.acme.id, at: noon)
    #expect(try desk.proposedLines(days) == ["-2 Sync Acme"])
    try expectMade(from: review, count: 1, in: desk.context)

    try desk.engine.removeFromTrackedTime(review, at: noon)
    #expect(try desk.proposedLines(days) == ["-1 Design review Acme", "-2 Sync Acme"])
}

@Test func `a meeting marked Not going is not offered, and after Going after all it is again`() throws {
    let desk = try Desk()
    let local = try localCalendarContext()
    let events = [
        proposedMeeting("Weekly", -8, at: 9, key: "weekly -8", series: "weekly"),
        proposedMeeting("Weekly", -1, at: 9, key: "weekly -1", series: "weekly"),
        proposedMeeting("Design review", -1, at: 10),
    ]
    func lines() throws -> [String] {
        let skips = try MeetingSkips(marksIn: local, for: events, trackedIn: desk.context)
        return try desk.proposedLines(desk.proposedDays(events, skips: skips))
    }

    try Attendance.notGoing.apply(to: events[2], in: local)
    #expect(try lines() == ["-1 Weekly Acme", "-8 Weekly Acme"])

    try Attendance.notGoingToAny.apply(to: events[1], in: local)
    #expect(try lines().isEmpty)

    try Attendance.goingAfterAll.apply(to: events[1], in: local)
    try Attendance.goingAfterAll.apply(to: events[2], in: local)
    #expect(try lines() == ["-1 Weekly Acme", "-1 Design review Acme", "-8 Weekly Acme"])
}

@Test func `a meeting on a workspace's day off by hand is not offered until he works anyway`() throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Design review", -1, at: 10), proposedMeeting("Planning", -1, at: 14, in: globexProjects),
    ]
    let days = desk.proposedDays(events)

    try desk.timeOff.takeDayOff(dayFromMonday(-1), in: prague, for: desk.acme)
    #expect(try desk.proposedLines(days) == ["-1 Planning Globex"])

    let offDay = try desk.offDay(events, on: dayFromMonday(-1))
    try desk.timeOff.markWorkedAnyway(onlyMark(offDay))
    #expect(try desk.proposedLines(days) == ["-1 Design review Acme", "-1 Planning Globex"])
}

@Test func `on a day off for every workspace nothing is offered`() throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Design review", -1, at: 10), proposedMeeting("Planning", -1, at: 14, in: globexProjects),
        proposedMeeting("Sync", -2, at: 9),
    ]

    try desk.timeOff.takeDayOff(dayFromMonday(-1), in: prague, for: nil)

    #expect(try desk.proposedLines(desk.proposedDays(events)) == ["-2 Sync Acme"])
}

@Test func `a meeting in an Out of office is not offered until he works anyway, and the other workspace's is`() throws {
    let desk = try Desk()
    let away = outOfOffice(dayFromMonday(-2), dayFromMonday(-1), isAllDay: true)
    let events = [
        away, proposedMeeting("Design review", -2, at: 10),
        proposedMeeting("Planning", -2, at: 14, in: globexProjects),
    ]
    let days = desk.proposedDays(events)
    #expect(try desk.proposedLines(days) == ["-2 Planning Globex"])

    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay(events, on: dayFromMonday(-2))))

    #expect(try desk.proposedLines(days) == ["-2 Design review Acme", "-2 Planning Globex"])
}

// MARK: - Dismiss

@Test func `a dismissed meeting leaves the group for good, and the series' other occurrence stays`() throws {
    let desk = try Desk()
    let weekly = proposedMeeting("Weekly", -1, at: 9, key: "weekly -1", series: "weekly")
    let events = [proposedMeeting("Weekly", -8, at: 9, key: "weekly -8", series: "weekly"), weekly]
    var log = AgentTimeLog()

    log.dismissMeeting(weekly.key, on: dayFromMonday(-1))

    #expect(try desk.proposedLines(desk.proposedDays(events), log: log) == ["-8 Weekly Acme"])
    #expect(log.dismissedMeetings == [weekly.key: dayFromMonday(-1)])
    #expect(try desk.proposedLines(desk.proposedDays(events), log: log, at: dayFromMonday(1, 12)) == [
        "-8 Weekly Acme",
    ])
}

@Test func `a dismissed meeting counts no time, and the day view still offers Add as meeting for it`() throws {
    let desk = try Desk()
    let review = proposedMeeting("Design review", -1, at: 10)
    var log = AgentTimeLog()
    log.dismissMeeting(review.key, on: dayFromMonday(-1))

    #expect(try desk.proposedLines(desk.proposedDays([review]), log: log).isEmpty)
    #expect(try entries(desk.context).isEmpty)
    let offers = try MeetingOffers(desk.offDay([review], on: dayFromMonday(-1)), in: desk.context, now: noon)
    #expect(try #require(offers.offer(for: review)).step == .add)

    try desk.engine.take(review, in: desk.acme.id, at: noon)
    try expectMade(from: review, count: 1, in: desk.context)
    #expect(try desk.proposedLines(desk.proposedDays([review]), log: log).isEmpty)
}

@Test func `a dismissed meeting that moves keeps its key and stays dismissed`() throws {
    let desk = try Desk()
    let review = proposedMeeting("Design review", -1, at: 10, key: "review")
    let moved = proposedMeeting("Design review", -1, at: 15, key: "review")
    var log = AgentTimeLog()
    log.dismissMeeting(review.key, on: dayFromMonday(-1))

    #expect(try desk.proposedLines(desk.proposedDays([moved]), log: log).isEmpty)
    #expect(try desk.proposedLines(desk.proposedDays([moved])) == ["-1 Design review Acme"])
}

// MARK: - The 14 days

@Test func `the group holds today and the 13 days before, not the 14th nor a later day`() throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Too old", -14, at: 10), proposedMeeting("Oldest", -13, at: 10),
        proposedMeeting("Today", 0, at: 9),
    ]

    #expect(try desk.proposedLines(desk.proposedDays(events)) == ["0 Today Acme", "-13 Oldest Acme"])
    #expect(try desk.proposedLines(desk.proposedDays(events), at: dayFromMonday(1, 12)) == [
        "0 Today Acme",
    ])
}

@Test func `a meeting across midnight is listed once, on its start day, and not when that day lies before the window`(
) throws {
    let desk = try Desk()
    let events = [
        proposedMeeting("Late call", -3, at: 23, 30), proposedMeeting("Older late call", -14, at: 23, 30),
    ]

    let lines = try desk.proposedLines(desk.proposedDays(events))

    #expect(lines == ["-3 Late call Acme"])
}

// MARK: - The Dev build's sample

@Test func `on the sample at 9:41 on Monday 12 January yesterday's Acme weekly waits, and Add takes it out`() throws {
    let now = local(1, 12, 9, 41, second: 30)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: context, now: now, calendar: prague)
    let workspaces = try Dictionary(
        context.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first },
    )
    let choices = counting((acmeTeam, workspaces["Acme"]), (globexProjects, workspaces["Globex"]))
    let window = ProposedMeetings.window(at: now, calendar: prague)
    let events = (0 ..< AgentTimeLog.keepingDays).flatMap { offset in
        SampleData.meetings(on: prague.date(byAdding: .day, value: offset, to: window.start) ?? now, in: prague)
    }
    let days = MeetingDay.days(in: window, calendar: prague, events: events, choices: choices)
    func group() throws -> ProposedMeetings {
        try ProposedMeetings(
            days, choices: choices, log: AgentTimeLog(), in: context, now: now, calendar: prague,
            keepsTime: sampleKeepsTime,
        )
    }
    func lines() throws -> [String] {
        try group().meetings.map { "\(prague.component(.day, from: $0.day)) \($0.offer.meeting.title)" }
    }
    let saturday = ["Acme weekly", "Globex planning", "Acme design review"]
    #expect(try lines() == ["11 Acme weekly"] + saturday.map { "10 \($0)" } + ["4 Acme weekly"]
        + saturday.map { "3 \($0)" })

    let weekly = try #require(try group().meetings.first)
    try TimerEngine(context: context).take(
        weekly.offer.meeting, in: weekly.offer.workspace?.id, note: weekly.offer.meeting.title, at: now,
    )

    #expect(try lines() == saturday.map { "10 \($0)" } + ["4 Acme weekly"] + saturday.map { "3 \($0)" })
    #expect(try entries(carrying: weekly.offer.meeting, in: context).map(\.workspace?.name) == ["Acme"])
}
