@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #185: which marks a meeting offers, and what Today's keys do with
// them on the timeline and in the list: Delete "Not going", ⇧Delete "Not
// going to any" on a repeating meeting, Return "Going after all" on a
// skipped one. On Monday 7 December 2026 in Prague at noon, on the sample
// workspaces of ``Desk``, with the working day from 9:00 to 17:00. Every
// title is invented.

private let noon = monday(12)

/// A meeting of the series `series`, as EventKit's adapter keys one: its
/// key is the series with the occurrence's start.
private func repeating(
    _ title: String, _ start: Date, _ end: Date, series: String, in calendarID: String = acmeTeam,
) -> CalendarEvent {
    let stamp = Int(start.timeIntervalSince1970)
    return CalendarEvent(
        id: "\(series)-\(stamp)", key: "\(series) \(stamp)", seriesKey: series, calendarID: calendarID,
        title: title, start: start, end: end,
    )
}

/// Over and not tracked, so it offers "Add as meeting". It repeats.
private let weekly = repeating("Acme weekly", monday(9), monday(10), series: "acme-weekly")
/// Under way at noon, so it offers no step. It does not repeat.
private let standup = calendarEvent("Acme standup", monday(11, 30), monday(12, 30))
/// Later, so it offers "Count for Acme". It does not repeat.
private let review = calendarEvent("Acme review", monday(14), monday(15))
/// Later, so it offers "Count for Globex". It repeats.
private let planning = repeating(
    "Globex planning", monday(15), monday(16), series: "globex-planning", in: globexProjects,
)

/// A desk and its local store of marks, read as Today reads its day at noon.
@MainActor
private struct SkipDesk {
    let desk: Desk
    let kept: ModelContext
    let choice = PlanChoice()
    let events = [weekly, standup, review, planning]

    init() throws {
        desk = try Desk()
        kept = try localCalendarContext()
    }

    /// The day's meetings with the marks as they stand, tracked ones never skipped.
    func meetings(on date: Date = noon) throws -> MeetingDay {
        try MeetingDay(
            date, in: prague, events: events, choices: desk.calendars,
            skips: MeetingSkips(marksIn: kept, for: events, trackedIn: desk.context),
        )
    }

    /// The day as Today reads it again after each change.
    func day() throws -> PlanningDay {
        try PlanningDay(meetings(), workingHours: nineToFive, in: desk.context, now: noon)
    }

    /// What `intent` does with `meeting` chosen on the timeline, as `mark title`,
    /// `step title`, `ignored` or `something else`.
    func press(_ intent: PlanChoice.Intent, on meeting: CalendarEvent) throws -> String {
        choice.choose(meeting)
        return switch try choice.press(intent, on: day(), planner: desk.planner, now: noon) {
        case let .attendance(mark, event): "\(mark) \(event.title)"
        case let .meeting(step, offer): "\(step) \(offer.meeting.title)"
        case .ignored: "ignored"
        default: "something else"
        }
    }

    /// The list of the day that holds `date` at `now`: Today's, or a past day's.
    func list(on date: Date = noon, at now: Date = noon) throws -> DayList {
        let meetings = try meetings(on: date)
        let log = try DayLog(day: date, in: desk.context, now: now, calendar: prague)
        let timeline = try DayTimeline(
            day: date, entries: log.items, meetings: meetings, choices: desk.calendars, in: desk.context, now: now,
            calendar: prague, workingHours: nineToFive,
        )
        guard now < MeetingDay.bounds(ofDayContaining: date, in: prague).end else {
            return try DayList(timeline, past: PastPlan(
                meetings, log: log, workingHours: nineToFive, in: desk.context, now: now,
            ))
        }
        let planning = try PlanningDay(meetings, workingHours: nineToFive, in: desk.context, now: now)
        return DayList(timeline, planning: planning)
    }
}

/// The row of `list` that shows the meeting titled `title`.
private func meetingRow(_ list: DayList, _ title: String) throws -> DayList.Row.ID? {
    try #require(list.rows.first { row in
        guard case let .item(item) = row.kind, case let .meeting(meeting) = item.kind else { return false }
        return meeting.title == title
    }).id
}

/// What Return, Delete and ⇧Delete mark on the row of `list` that shows
/// `title`, each as its mark or `none`.
private func listMarks(_ list: DayList, on title: String) throws -> [String] {
    let id = try meetingRow(list, title)
    return [DayList.Intent.open, .remove, .removeSeries].map { intent in
        list.attendance(intent, on: id).map { "\($0.0)" } ?? "none"
    }
}

// MARK: - What a meeting offers

@MainActor
@Test func `a meeting not tracked offers Not going, and Not going to any too when it repeats`() throws {
    let day = try SkipDesk().day()
    let offers = [weekly, standup, review, planning].map { day.meetingOffers.offer(for: $0) }

    #expect(offers.map { $0?.attendances } == [
        [.notGoing, .notGoingToAny], [.notGoing], [.notGoing], [.notGoing, .notGoingToAny],
    ])
    #expect(offers.map { $0?.attendanceOnDelete } == [.notGoing, .notGoing, .notGoing, .notGoing])
    #expect(offers.map { $0?.attendanceOnShiftDelete } == [.notGoingToAny, nil, nil, .notGoingToAny])
}

@MainActor
@Test func `an added or counted meeting offers no mark until it is removed from tracked time`() throws {
    let skip = try SkipDesk()
    try skip.desk.engine.take(weekly, in: skip.desk.acme.id, at: noon)
    try skip.desk.engine.count(planning, for: skip.desk.globex.id, at: noon)

    let tracked = try skip.day()
    #expect(tracked.meetingOffers.offer(for: weekly)?.attendances == [])
    #expect(tracked.meetingOffers.offer(for: planning)?.attendances == [])

    try skip.desk.engine.removeFromTrackedTime(planning, at: noon)
    #expect(try skip.day().meetingOffers.offer(for: planning)?.attendances == [.notGoing, .notGoingToAny])
}

// MARK: - The timeline's keys

@MainActor
@Test func `the Delete key marks a meeting not going, ⇧Delete a repeating one's series, on any meeting`() throws {
    let skip = try SkipDesk()

    #expect(try skip.press(.remove, on: weekly) == "notGoing Acme weekly")
    #expect(try skip.press(.removeSeries, on: weekly) == "notGoingToAny Acme weekly")
    #expect(try skip.press(.remove, on: standup) == "notGoing Acme standup")
    #expect(try skip.press(.removeSeries, on: standup) == "ignored")
    #expect(try skip.press(.remove, on: review) == "notGoing Acme review")
    #expect(try skip.press(.removeSeries, on: review) == "ignored")
    #expect(try skip.press(.removeSeries, on: planning) == "notGoingToAny Globex planning")
    #expect(skip.choice.item == .meeting(planning.key))
    // A key only names the mark. The view keeps it.
    #expect(try skip.kept.fetchCount(FetchDescriptor<SkippedMeeting>()) == 0)
}

@MainActor
@Test func `on an added or counted meeting Delete still asks to remove it, and ⇧Delete does nothing`() throws {
    let skip = try SkipDesk()
    try skip.desk.engine.take(weekly, in: skip.desk.acme.id, at: noon)
    try skip.desk.engine.count(planning, for: skip.desk.globex.id, at: noon)

    #expect(try skip.press(.remove, on: weekly) == "remove Acme weekly")
    #expect(try skip.press(.removeSeries, on: weekly) == "ignored")
    #expect(try skip.press(.remove, on: planning) == "remove Globex planning")
    #expect(try skip.press(.removeSeries, on: planning) == "ignored")
}

@MainActor
@Test func `the Return key takes back a meeting skipped by occurrence or series, and the arrows stop at it`() throws {
    let skip = try SkipDesk()
    try Attendance.notGoing.apply(to: review, in: skip.kept)
    try Attendance.notGoingToAny.apply(to: planning, in: skip.kept)
    let items = try PlanChoice.items(of: skip.day())

    #expect(items.contains(.meeting(review.key)))
    #expect(items.contains(.meeting(planning.key)))
    for meeting in [review, planning] {
        #expect(try skip.press(.remove, on: meeting) == "ignored", "\(meeting.title)")
        #expect(try skip.press(.removeSeries, on: meeting) == "ignored", "\(meeting.title)")
        #expect(try skip.press(.longer, on: meeting) == "ignored", "\(meeting.title)")
        #expect(try skip.press(.open, on: meeting) == "goingAfterAll \(meeting.title)")
        #expect(skip.choice.item == .meeting(meeting.key))
    }
}

@MainActor
@Test func `the ⇧Delete key on a planned block or break removes it, as Delete does`() throws {
    let skip = try SkipDesk()
    let block = try skip.desk.add(skip.desk.acme, monday(16), 60, on: skip.day().plan.day, now: noon)
    let lunch = try skip.desk.storedBreak(monday(12, 30), 30)

    for item in [PlanChoice.Item.block(block.id), .plannedBreak(lunch.id)] {
        for _ in 0 ..< 20 where skip.choice.item != item {
            _ = try skip.choice.press(.next, on: skip.day(), planner: skip.desk.planner, now: noon)
        }
        try #require(skip.choice.item == item)
        let outcome = try skip.choice.press(.removeSeries, on: skip.day(), planner: skip.desk.planner, now: noon)
        guard case .planned = outcome else {
            Issue.record("⇧Delete did not remove \(item)")
            continue
        }
    }
    #expect(try skip.desk.context.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
}

// MARK: - The list's keys

@MainActor
@Test func `in the list Delete marks Not going, ⇧Delete Not going to any, Return takes a skipped one back`() throws {
    let skip = try SkipDesk()
    try Attendance.notGoing.apply(to: review, in: skip.kept)

    let list = try skip.list()

    #expect(try listMarks(list, on: "Acme weekly") == ["none", "notGoing", "notGoingToAny"])
    #expect(try listMarks(list, on: "Acme standup") == ["none", "notGoing", "none"])
    #expect(try listMarks(list, on: "Acme review") == ["goingAfterAll", "none", "none"])
    #expect(try listMarks(list, on: "Globex planning") == ["none", "notGoing", "notGoingToAny"])
    // A skipped meeting takes no other action, and ⇧Delete never acts on a meeting's row.
    #expect(try list.action(.open, on: meetingRow(list, "Acme review")) == nil)
    #expect(try list.action(.removeSeries, on: meetingRow(list, "Acme weekly")) == nil)
}

@MainActor
@Test func `in the list a tracked meeting takes no mark, Delete asks to remove it, ⇧Delete removes a block`() throws {
    let skip = try SkipDesk()
    try skip.desk.engine.take(weekly, in: skip.desk.acme.id, at: noon)
    try skip.desk.stored(skip.desk.acme, monday(16), 60)

    let list = try skip.list()

    #expect(try listMarks(list, on: "Acme weekly") == ["none", "none", "none"])
    #expect(try actionLine(list.action(.remove, on: meetingRow(list, "Acme weekly"))) == "remove meeting Acme weekly")
    #expect(try actionLine(list.action(.removeSeries, on: listRow(list, "16:00–17:00 planned Acme").id))
        == "remove block Acme")
}

@MainActor
@Test func `a past day's list marks its meetings with the same keys`() throws {
    let skip = try SkipDesk()
    try Attendance.notGoingToAny.apply(to: planning, in: skip.kept)

    let past = try skip.list(at: tuesday(9))

    #expect(try listMarks(past, on: "Acme weekly") == ["none", "notGoing", "notGoingToAny"])
    #expect(try listMarks(past, on: "Globex planning") == ["goingAfterAll", "none", "none"])
}

// MARK: - The timeline and the panel

@MainActor
@Test func `a skipped meeting is an item offering Going after all alone, and the panel's Today leaves it out`() throws {
    let skip = try SkipDesk()
    try Attendance.notGoing.apply(to: review, in: skip.kept)
    let timeline = try DayTimeline(
        day: noon, entries: [], meetings: skip.meetings(), choices: skip.desk.calendars, in: skip.desk.context,
        now: noon, calendar: prague,
    )
    func item(_ meeting: CalendarEvent) throws -> DayTimeline.Item {
        try #require(timeline.items.first { item in
            if case let .meeting(shown) = item.kind {
                shown.key == meeting.key
            } else {
                false
            }
        })
    }

    let skipped = try item(review)
    #expect(skipped.isSkipped)
    #expect(skipped.offer == nil)
    #expect(skipped.attendances == [.goingAfterAll])
    #expect(skipped.workspace?.name == "Acme")
    #expect(try item(weekly).attendances == [.notGoing, .notGoingToAny])
    #expect(try !item(weekly).isSkipped)
    let ahead = timeline.ahead(of: noon).compactMap { item -> String? in
        if case let .meeting(meeting) = item.kind {
            meeting.title
        } else {
            nil
        }
    }
    #expect(ahead == ["Acme standup", "Globex planning"])
}
