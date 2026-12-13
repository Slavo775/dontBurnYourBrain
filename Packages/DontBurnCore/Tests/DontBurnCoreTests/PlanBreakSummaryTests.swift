@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: the plan's summary with planned breaks and blocks outside the
// working hours, the day with no calendar, and History, which shows no
// planned break. Monday 7 December 2026 in Prague, the working day from 9:00
// to 17:00, with Acme weekly from 10 to 11 and Globex sync from 14 to 14:30
// counted, planned at 8:00 unless said.

extension Desk {
    /// Monday as Today plans it at `now`, around ``mondayMeetings``.
    func mondayPlanning(at now: Date = morning) throws -> PlanningDay {
        try PlanningDay(mondayMeetings, workingHours: nineToFive, in: context, now: now)
    }
}

/// Each workspace's column as `workspace planned/done` in minutes.
private func columnLines(_ summary: DayPlan.Summary) -> [String] {
    summary.workspaces.map { "\($0.workspace.name) \(Int($0.planned / 60))/\(Int($0.done / 60))" }
}

@Test func `a day with lunch and an evening block: planned, no plan yet, breaks, outside and columns`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 60)
    try desk.addBreak(monday(12), 60)
    try desk.add(desk.globex, monday(15), 45)
    try desk.add(desk.acme, monday(19), 60)

    let summary = try desk.mondayPlanning().summary()

    #expect(summary.target == mins(480))
    // 9–10 Acme, 10–11 Acme weekly, 12–13 lunch, 14–14:30 Globex sync, 15–15:45 Globex.
    #expect(summary.planned == mins(255))
    #expect(summary.meetings == mins(90))
    // 11–12, 13–14, 14:30–15 and 15:45–17: lunch is not free time, and 19–20 lies outside.
    #expect(summary.unplanned == mins(225))
    #expect(summary.breaks == mins(60))
    #expect(summary.outsideHours == mins(60))
    // The evening block is in no column, and lunch in none either.
    #expect(columnLines(summary) == ["Acme 60/0", "Globex 45/0"])
}

@Test func `an evening block alone is outside hours only, and a break at 18:00 is on Breaks only`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(19), 60)
    try desk.addBreak(monday(18), 30, "Dinner")

    let summary = try desk.mondayPlanning().summary()

    #expect(summary.planned == mins(90))
    #expect(summary.unplanned == mins(390))
    #expect(summary.breaks == mins(30))
    #expect(summary.outsideHours == mins(60))
    #expect(columnLines(summary).isEmpty)
}

@Test func `a block across the end of the working day counts its inside part as planned and the rest outside`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(16, 30), 60)
    try desk.add(desk.globex, monday(8, 15), 60)

    let summary = try desk.mondayPlanning().summary()

    // 9:00–9:15 and 16:30–17:00 inside, besides the two meetings.
    #expect(summary.planned == mins(135))
    #expect(summary.outsideHours == mins(75))
    #expect(columnLines(summary) == ["Acme 30/0", "Globex 15/0"])
}

@Test func `breaks that overlap count their shared time once, and a started break still counts as planned`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.storedBreak(monday(12, 30), 60, "Walk")
    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12))

    let summary = try desk.mondayPlanning(at: monday(12)).summary()

    #expect(summary.breaks == mins(90))
    #expect(summary.outsideHours == 0)
    #expect(columnLines(summary).isEmpty)
    // 10–11 and 14–14:30 meetings, 12–13:30 breaks.
    #expect(summary.planned == mins(180))
}

// MARK: - When the calendar is missing

@Test func `with no calendar the whole day is free, and a break, a drawn and an evening block are planned`() throws {
    let desk = try Desk()
    let now = monday(11, 30)
    let noCalendar = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    let day = try PlanningDay(noCalendar, workingHours: nineToFive, in: desk.context, now: now)
    #expect(day.openings.map(\.interval) == [stretch(now, local(12, 8))])
    let opening = try #require(day.openings.first)

    let drawn = day.draft(for: NewPlanItem(start: now, minutes: 90, end: opening.interval.end))
    try desk.planner.add(drawn, on: noCalendar, now: now)
    // The last "Break for" length was an hour, so the lunch break opens at an hour.
    var lunch = day.draft(
        for: NewPlanItem(start: monday(13), minutes: nil, end: opening.interval.end, isBreak: true),
        lastBreakMinutes: 60,
    )
    lunch.name = "Lunch"
    try desk.planner.add(lunch, on: noCalendar, now: now)
    try desk.planner.add(
        day.draft(for: NewPlanItem(start: monday(19), minutes: nil, end: opening.interval.end)), on: noCalendar,
        now: now,
    )
    let after = try PlanningDay(noCalendar, workingHours: nineToFive, in: desk.context, now: now)
    let summary = try after.summary()

    #expect(after.openings.map(\.interval) == [stretch(monday(14), monday(19)), stretch(monday(20), local(12, 8))])
    #expect(blockLines(after.plan.blocks) == ["Acme 11:30+90", "Acme 19:00+60"])
    #expect(breakLines(after.plan.breaks) == ["Lunch 13:00+60"])
    #expect(summary.meetings == 0)
    #expect(summary.breaks == mins(60))
    #expect(summary.outsideHours == mins(60))

    let due = try DuePlan(DayOff(nil, in: desk.context, now: now, calendar: prague), in: desk.context, calendar: prague)
    #expect(due.announcements.map(\.date) == [now, monday(13), monday(19)])
    #expect(due.announcements.map(\.isBreak) == [false, true, false])
    #expect(try itemLine(DuePlan(
        DayOff(nil, in: desk.context, now: monday(13, 5), calendar: prague), in: desk.context, calendar: prague,
    ).offeredItem) == "Lunch 13:00+60")
}

// MARK: - History

@Test func `the plan History shows for a past day leaves its planned breaks out, started or not`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.addBreak(monday(16), 30, "Walk")
    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12))
    let now = tuesday(9)
    let log = try DayLog(day: monday(0), in: desk.context, now: now, calendar: prague)

    let past = try PastPlan(desk.day(), log: log, workingHours: nineToFive, in: desk.context, now: now)

    #expect(past.blocks.map { blockLine($0.block) } == ["Acme 11:00+60"])
    #expect(past.blocks.map(\.isMissed) == [true])
    #expect(try desk.storedBreaks().count == 2)
}
