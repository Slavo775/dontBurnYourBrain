@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: a meeting that is not counted, and an Out of office entry, are
// never offered as a meeting entry: not by the panel's question, not by the
// question about time away, not by Today. Times are minutes after nine, and
// Acme runs a block of two hours from then. Time off is never an entry and
// never time worked.

/// Acme design review from 20 to 40 minutes after nine, and Globex sync from 10 to 30.
private let designReview = meetingEvent(20, 40)
private let globexSync = meetingEvent(10, 30, title: "Globex sync", in: globexProjects)

/// An Acme Out of office entry, known by its title, over the first hour.
private let acmeAway = CalendarEvent(id: "ooo", calendarID: acmeTeam, title: "OOO", start: nine, end: at(60))

/// The day of nine with `events`, counted in the desk's own workspaces.
private func ninesDay(_ desk: Desk, _ events: [CalendarEvent]) -> MeetingDay {
    MeetingDay(nine, in: prague, events: events, choices: desk.calendars)
}

/// The meeting the panel asks about at `now` minutes after nine.
private func asked(_ desk: Desk, _ events: [CalendarEvent], at now: Double) throws -> CalendarEvent? {
    _ = try desk.engine.settle(at: at(now))
    return try MeetingQuestion(askedAfter: nine).meeting(in: ninesDay(desk, events), with: desk.engine, at: at(now))
}

/// The titles of the meetings on Today at `now`, each with ` +` when it is marked not tracked.
private func today(_ desk: Desk, _ events: [CalendarEvent], at now: Double) throws -> [String] {
    _ = try desk.engine.settle(at: at(now))
    let timeline = try DayTimeline(
        day: nine, entries: DayLog(day: nine, in: desk.context, now: at(now), calendar: prague).items,
        meetings: ninesDay(desk, events), choices: desk.calendars, in: desk.context, now: at(now), calendar: prague,
    )
    return timeline.items.compactMap { item in
        guard case let .meeting(meeting) = item.kind else { return nil }
        return meeting.title + (item.isNotTracked ? " +" : "")
    }
}

// MARK: - The panel's question

@Test func `the panel never asks about a meeting that is not counted, nor about an Out of office entry`() throws {
    let desk = try acmeBlock()

    #expect(try asked(desk, [designReview, globexSync], at: 50) == designReview)
    #expect(try asked(desk, [designReview, globexSync, acmeAway], at: 50) == globexSync)
    #expect(try asked(desk, [designReview, acmeAway], at: 50) == nil)
    #expect(try asked(desk, [acmeAway], at: 50) == nil)
    let unavailable = CalendarEvent(
        id: "away", calendarID: globexProjects, title: "Globex offsite", start: at(20), end: at(40),
        availability: .unavailable,
    )
    #expect(try asked(desk, [unavailable], at: 50) == nil)

    try desk.timeOff.takeDayOff(nine, in: prague, for: nil)
    #expect(try asked(desk, [designReview, globexSync], at: 50) == nil)
}

// MARK: - The question about time away

@Test func `the question about time away never names a meeting not counted, nor an Out of office entry`() throws {
    let desk = try acmeBlock()
    let span = away(20, 40)
    let early = meetingEvent(15, 25)
    let late = meetingEvent(30, 50, title: "Globex planning", in: globexProjects)

    #expect(try desk.engine.meeting(during: span, in: ninesDay(desk, [early, late])) == early)
    #expect(try desk.engine.meeting(during: span, in: ninesDay(desk, [early, late, acmeAway])) == late)
    #expect(try desk.engine.meeting(during: span, in: ninesDay(desk, [early, acmeAway])) == nil)
    #expect(try desk.engine.meeting(during: span, in: ninesDay(desk, [acmeAway])) == nil)

    try desk.timeOff.takeDayOff(nine, in: prague, for: desk.globex)
    #expect(try desk.engine.meeting(during: span, in: ninesDay(desk, [early, late, acmeAway])) == nil)
}

// MARK: - Today

@Test func `today lists a meeting not counted but never marks it, and never lists an Out of office entry`() throws {
    let desk = try acmeBlock()

    #expect(try today(desk, [designReview, globexSync], at: 50) == ["Globex sync +", "Design review +"])
    #expect(try today(desk, [designReview, globexSync, acmeAway], at: 50) == ["Globex sync +", "Design review"])

    try desk.timeOff.takeDayOff(nine, in: prague, for: nil)
    #expect(try today(desk, [designReview, globexSync], at: 50) == ["Globex sync", "Design review"])
}

/// Card #131: a mark worked anyway no longer makes its workspace off, so a
/// meeting in its hours counts and is offered again.
@Test func `worked anyway, the time counts again, so a meeting in it is offered, and the mark stands`() throws {
    let desk = try acmeBlock()
    try desk.timeOff.markWorkedAnyway(#require(TimeOffDay(ninesDay(desk, [acmeAway]), in: desk.context).marks.first))

    #expect(try asked(desk, [designReview, acmeAway], at: 50) == designReview)
    #expect(try today(desk, [designReview, acmeAway], at: 50) == ["Design review +"])
    // With the entry gone, the mark stands on its own times, and still takes nothing off.
    #expect(try markLines(TimeOffDay(ninesDay(desk, [designReview]), in: desk.context), desk) == [
        "Acme calendar 15 10:00–15 11:00 *",
    ])
    #expect(try today(desk, [designReview], at: 50) == ["Design review +"])
    #expect(try asked(desk, [globexSync], at: 50) == globexSync)
}

@Test func `worked anyway, the question about time away names a meeting in that time again`() throws {
    let desk = try acmeBlock()
    let early = meetingEvent(15, 25)

    #expect(try desk.engine.meeting(during: away(20, 40), in: ninesDay(desk, [early, acmeAway])) == nil)
    try desk.timeOff.markWorkedAnyway(#require(TimeOffDay(ninesDay(desk, [acmeAway]), in: desk.context).marks.first))
    #expect(try desk.engine.meeting(during: away(20, 40), in: ninesDay(desk, [early, acmeAway])) == early)
}

@Test func `an OOO entry shown as free with others invited is offered as a meeting, as any meeting is`() throws {
    let desk = try acmeBlock()
    let shared = CalendarEvent(
        id: "shared", calendarID: globexProjects, title: "OOO: Globex team", start: at(10), end: at(30),
        availability: .free,
    )

    #expect(try asked(desk, [shared], at: 50) == shared)
    #expect(try today(desk, [shared], at: 50) == ["OOO: Globex team +"])
    #expect(try desk.engine.meeting(during: away(20, 40), in: ninesDay(desk, [shared])) == shared)
}

// MARK: - Never an entry, never time worked

/// What the store holds as time worked at `now`: the day, the week and the
/// month, the designReview, the export and the plan's summary of `day`.
private func timeWorked(_ context: ModelContext, now: Date, day: MeetingDay) throws -> [String] {
    let log = try DayLog(day: now, in: context, now: now, calendar: prague)
    let ranges = try [HistoryRange.Span.week, .month].map {
        try RangeTotals(HistoryRange($0, containing: now, calendar: prague), in: context, now: now, calendar: prague)
    }
    let review = try TimeReview(day: now, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    let month = try #require(ranges.last?.range)
    let export = try EntryExport.entries(
        startingIn: DateInterval(start: month.start, end: month.end), in: context, now: now,
    )
    let summary = try DayPlan(day, in: context, now: now).summary(of: nineToFive.interval(on: day, in: prague))
    return try [
        "day \(log.total) \(log.items.count)",
        "ranges \(ranges.map { "\($0.total.tracked)/\($0.total.breaks)/\($0.totals.count)" })",
        "review \(review.tracked) \(review.toSend) \(reviewLines(review))",
        "export \(EntryExport.csv(export, timeZone: prague.timeZone))",
        "summary \(summary.target) \(summary.meetings) \(summary.unplanned) "
            + "\(summary.workspaces.map { "\($0.workspace.name) \($0.planned) \($0.done)" })",
        "entries \(context.fetchCount(FetchDescriptor<TimeEntry>()))",
        "blocks \(context.fetchCount(FetchDescriptor<TimeBlock>()))",
    ]
}

@Test func `time off is never an entry nor time worked: totals, review, export and summary stay the same`() throws {
    let now = local(12, 7, 14)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
    let choices = counting((acmeTeam, workspaces[0].id), (globexProjects, workspaces[1].id))
    let meetings = SampleData.meetings(on: now, in: prague)
    let before = try timeWorked(context, now: now, day: MeetingDay(now, in: prague, events: meetings, choices: choices))
    #expect(before.count == 7)

    let away = [
        outOfOffice(local(12, 7, 9), local(12, 7, 12), in: globexProjects),
        outOfOffice(local(12, 7, 13), local(12, 7, 15), key: "ooo-2"),
    ]
    let day = MeetingDay(now, in: prague, events: meetings + away, choices: choices)
    let planner = TimeOffPlanner(context: context)
    try planner.takeDayOff(now, in: prague, for: workspaces[0])
    try planner.takeDayOff(now, in: prague, for: nil)
    try planner.takeDayOff(local(12, 1, 12), in: prague, for: workspaces[2])
    for mark in try TimeOffDay(day, in: context).marks where mark.source == .calendar {
        try planner.markWorkedAnyway(mark)
    }
    #expect(try context.fetchCount(FetchDescriptor<TimeOff>()) == 5)

    #expect(try timeWorked(context, now: now, day: day) == before)
}
