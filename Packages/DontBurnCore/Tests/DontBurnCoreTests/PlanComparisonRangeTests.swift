@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #135: a week's or a month's plan against what happened sums the past
// days that compare, read in Prague. And the sample History of the Dev build,
// `-DontBurnSamplePlan history`, gives the numbers its documentation names.

/// A block of `workspace` planned from `plan.start` for `plan.minutes`,
/// started from the plan at `start` and run for `ran` minutes, with its work entry.
private func ranFromPlan(
    _ desk: Desk, _ workspace: Workspace, plan: (start: Date, minutes: Int), start: Date, ran: Int,
) throws {
    let block = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: ran, state: .done)
    block.keptPlannedStart = plan.start
    block.keptPlannedMinutes = plan.minutes
    desk.context.insert(block)
    desk.context.insert(TimeEntry(workspace: workspace, start: start, end: start + mins(Double(ran)), block: block))
    try desk.context.save()
}

/// A block of `workspace` started by hand at `start`, run for `ran` minutes, with its work entry.
private func ranByHand(_ desk: Desk, _ workspace: Workspace, start: Date, ran: Int) throws {
    let block = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: ran, state: .done)
    desk.context.insert(block)
    desk.context.insert(TimeEntry(workspace: workspace, start: start, end: start + mins(Double(ran)), block: block))
    try desk.context.save()
}

/// The week of Monday 7 December 2026, read on Friday 11 December at 15:00.
/// Monday and Tuesday compare. Wednesday has no plan, Thursday is off as a
/// whole with a plan, and Friday is today, so those three are left out.
private func plannedWeek() throws -> Desk {
    let desk = try Desk()
    try ranFromPlan(desk, desk.acme, plan: (local(12, 7, 9), 60), start: local(12, 7, 9), ran: 60)
    try ranByHand(desk, desk.globex, start: local(12, 7, 10), ran: 30)
    try ranFromPlan(desk, desk.globex, plan: (local(12, 8, 9), 90), start: local(12, 8, 9, 30), ran: 90)
    try desk.stored(desk.personal, local(12, 8, 14), 30)
    try insert(desk.context, desk.acme, local(12, 9, 9), local(12, 9, 11))
    try desk.stored(desk.acme, local(12, 10, 9), 60)
    try insert(desk.context, desk.personal, local(12, 10, 9), local(12, 10, 10))
    try desk.timeOff.takeDayOff(local(12, 10, 12), in: prague, for: nil)
    try ranFromPlan(desk, desk.acme, plan: (local(12, 11, 9), 60), start: local(12, 11, 9), ran: 60)
    return desk
}

/// The time History's week and month are read at in these tests.
private let weekNow = local(12, 11, 15)

/// The logs of `days` of December 2026 at `now`.
private func decemberLogs(_ desk: Desk, _ days: ClosedRange<Int>, at now: Date = weekNow) throws -> [DayLog] {
    try days.map { try DayLog(day: local(12, $0), in: desk.context, now: now, calendar: prague) }
}

/// The comparison of `logs` at `now`, with no calendar.
private func rangeComparison(_ desk: Desk, _ logs: [DayLog], at now: Date = weekNow) throws -> PlanComparison? {
    try PlanComparison(
        days: logs, meetings: [], workingHours: nineToFive, in: desk.context, now: now, calendar: prague,
    )
}

@Test func `a week sums only its past days that compare, leaving out today, a day with no plan and a day off`() throws {
    let desk = try plannedWeek()

    let week = try #require(try rangeComparison(desk, decemberLogs(desk, 7 ... 13)))

    // Monday: Acme 60 of 60, Globex 30 by hand. Tuesday: Globex 90 of 90 started late, Personal 30 missed.
    #expect(comparisonLines(week) == ["Acme 60/60", "Globex 120/90", "Personal 0/30", "unplanned 30"])
}

@Test func `a month sums the same days as each of its days compares on its own`() throws {
    let desk = try plannedWeek()
    let logs = try decemberLogs(desk, 1 ... 31)

    let month = try #require(try rangeComparison(desk, logs))

    let compared = try logs.compactMap { log -> PlanComparison? in
        let day = MeetingDay(log.day, in: prague, events: [], choices: CalendarChoices([]))
        let plan = try PastPlan(day, log: log, workingHours: nineToFive, in: desk.context, now: weekNow)
        return plan.compares ? plan.comparison : nil
    }
    #expect(compared.count == 2)
    #expect(comparisonLines(month) == comparisonLines(PlanComparison(summing: compared)))
    #expect(comparisonLines(month) == ["Acme 60/60", "Globex 120/90", "Personal 0/30", "unplanned 30"])
}

@Test func `a week where no day compares has no comparison`() throws {
    let desk = try plannedWeek()

    #expect(try rangeComparison(desk, decemberLogs(desk, 9 ... 13)) == nil)
    #expect(try rangeComparison(desk, []) == nil)
    let empty = try Desk()
    #expect(try rangeComparison(empty, decemberLogs(empty, 7 ... 13)) == nil)
}

@Test func `a week read before its days are over leaves them out until they are`() throws {
    let desk = try plannedWeek()
    let mondayEvening = local(12, 7, 18)

    #expect(try rangeComparison(desk, decemberLogs(desk, 7 ... 13, at: mondayEvening), at: mondayEvening) == nil)
    let tuesdayNoon = local(12, 8, 12)
    let week = try #require(try rangeComparison(desk, decemberLogs(desk, 7 ... 13, at: tuesdayNoon), at: tuesdayNoon))
    #expect(comparisonLines(week) == ["Acme 60/60", "Globex 30/0", "unplanned 30"])
}

// MARK: - The sample History

/// The Dev build's fixed time for the sample History, Thursday 15 January 2026, 9:41:30 in Prague.
private let sampleNow = local(1, 15, 9, 41, second: 30)

/// The sample set with its history and the history sample plan, seeded at ``sampleNow``.
private func sampleHistory() throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: sampleNow, calendar: prague)
    try SampleData.seedHistory(into: context, now: sampleNow, calendar: prague)
    try SamplePlan.history.seedHistory(into: context, now: sampleNow, calendar: prague)
    return context
}

/// The past plan of `date`'s day in the sample, with the sample meetings counted when `withMeetings`.
private func samplePlan(on date: Date, in context: ModelContext, withMeetings: Bool) throws -> PastPlan {
    let day = withMeetings
        ? MeetingDay(date, in: prague, events: SampleData.meetings(on: date, in: prague), choices: CalendarChoices(
            SampleData.calendars.map { CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil) },
        ))
        : MeetingDay(date, in: prague, events: [], choices: CalendarChoices([]))
    let log = try DayLog(day: date, in: context, now: sampleNow, calendar: prague)
    return try PastPlan(day, log: log, workingHours: .standard, in: context, now: sampleNow)
}

@Test(arguments: [true, false])
func `the sample's Thursday 8 January gives the numbers History shows, with or without calendars`(
    withMeetings: Bool,
) throws {
    let context = try sampleHistory()

    let plan = try samplePlan(on: local(1, 8, 12), in: context, withMeetings: withMeetings)

    #expect(plan.compares)
    #expect(comparisonLines(plan.comparison) == [
        "Acme 120/90", "Globex 150/90", "Personal 0/45", "unplanned 60",
    ])
    #expect(plan.blocks.map { onClock($0.interval.start) } == ["8 11:30", "8 13:30", "8 16:00"])
    #expect(plan.blocks.map(\.isMissed) == [false, false, true])
}

@Test func `the sample's day off and day with no plan do not compare, and its week and month are Thursday's`() throws {
    let context = try sampleHistory()

    let dayOff = try samplePlan(on: local(1, 7, 12), in: context, withMeetings: true)
    #expect(!dayOff.compares)
    let offLines = dayOff.blocks.map { "\($0.block.workspace?.name ?? "-") \(onClock($0.interval.start))" }
    #expect(offLines == ["Acme 7 14:00"])
    #expect(dayOff.blocks.map(\.isMissed) == [true])
    let noPlan = try samplePlan(on: local(1, 6, 12), in: context, withMeetings: true)
    #expect(!noPlan.compares)
    #expect(noPlan.blocks.isEmpty)

    for days in [5 ... 11, 1 ... 31] {
        let logs = try days.map { try DayLog(day: local(1, $0), in: context, now: sampleNow, calendar: prague) }
        let range = try #require(try PlanComparison(
            days: logs, meetings: [], workingHours: .standard, in: context, now: sampleNow, calendar: prague,
        ))
        #expect(comparisonLines(range) == ["Acme 120/90", "Globex 150/90", "Personal 0/45", "unplanned 60"])
    }
}
