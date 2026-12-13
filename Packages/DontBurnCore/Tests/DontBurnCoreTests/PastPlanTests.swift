@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #135: a past day's plan as it stood at the end of the day, beside what
// was tracked. Monday 7 December 2026 in Prague is over at Tuesday 9:00, the
// working day runs from 9:00 to 17:00, and both sample calendars count in the
// desk's own workspaces, with no meeting on the day.

/// Monday as it happened. Acme worked 9:00–9:30 with no block, and sat in a
/// meeting entry 10:30–11:00. Acme's block, planned 11:00 for 60 minutes, was
/// started late at 11:15, straight after that meeting, so it kept its 60
/// minutes, was lengthened by 15 minutes and ran to 12:30. Globex's
/// block, planned 15:00 for 45 minutes, was never started. Personal's, planned
/// 16:30 for 30 minutes, was removed during the day. Globex worked 13:00–13:30
/// in a block started by hand, and Acme took a break 13:40–13:50 with no block.
private func pastMonday() throws -> Desk {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(9), monday(9, 30))
    try insert(desk.context, desk.acme, monday(10, 30), monday(11), kind: .meeting)
    let late = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(15), 45)
    let removed = try desk.add(desk.personal, monday(16, 30), 30)
    try desk.engine.start(planned: late, at: monday(11, 15))
    try desk.engine.extend(by: 15, at: monday(12))
    _ = try desk.engine.settle(at: monday(12, 30))
    try desk.planner.remove(removed)
    try desk.engine.start(desk.globex, minutes: 30, at: monday(13))
    _ = try desk.engine.settle(at: monday(13, 30))
    try insert(desk.context, desk.acme, monday(13, 40), monday(13, 50), kind: .break)
    return desk
}

/// Monday's log at `now`, read in Prague.
private func mondayLog(_ desk: Desk, at now: Date = tuesday(9)) throws -> DayLog {
    try DayLog(day: monday(0), in: desk.context, now: now, calendar: prague)
}

/// Monday's past plan at `now`, Tuesday 9:00 unless said, beside its log.
private func mondayPlan(_ desk: Desk, at now: Date = tuesday(9)) throws -> PastPlan {
    try PastPlan(desk.day(), log: mondayLog(desk, at: now), workingHours: nineToFive, in: desk.context, now: now)
}

/// Each block of `plan` as `workspace start–end`, with `missed` once missed.
private func planLines(_ plan: PastPlan) -> [String] {
    plan.blocks.map { block in
        let missed = block.isMissed ? " missed" : ""
        let end = onClock(block.interval.end)
        return "\(block.block.workspace?.name ?? "-") \(onClock(block.interval.start))–\(end)\(missed)"
    }
}

/// Each workspace of `comparison` as `name done/planned` in minutes, then the unplanned minutes.
func comparisonLines(_ comparison: PlanComparison) -> [String] {
    comparison.workspaces.map { "\($0.workspace.name) \(Int($0.done / 60))/\(Int($0.planned / 60))" }
        + ["unplanned \(Int(comparison.unplanned / 60))"]
}

@Test func `a block started from the plan keeps the plan as it stood before, and nothing changes it after`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try desk.planner.move(block, to: monday(11, 30), on: mondayMeetings, now: morning)
    try desk.planner.changeLength(of: block, to: 45, on: mondayMeetings, now: morning)
    #expect(block.keptPlannedStart == nil)
    #expect(block.keptPlannedMinutes == nil)

    try desk.engine.start(planned: block, at: monday(11, 40))

    // Started late with no work before, it runs only to its planned end at 12:15, and the plan is kept whole.
    #expect(block.keptPlannedStart == monday(11, 30))
    #expect(block.keptPlannedMinutes == 45)
    #expect(blockLine(block) == "Acme 11:40+35")
    try desk.engine.extend(by: 15, at: monday(12))
    try desk.engine.end(at: monday(12, 20))
    #expect(blockLine(block) == "Acme 11:40+50")
    let reread = try #require(try blocks(desk.restarted().context).first)
    #expect(reread.keptPlannedStart == monday(11, 30))
    #expect(reread.keptPlannedMinutes == 45)
    #expect(reread.keptPlan == DateInterval(start: monday(11, 30), duration: mins(45)))
}

@Test func `a block started by hand or switched to keeps no plan, and one still planned has none yet`() throws {
    let desk = try Desk()
    let planned = try desk.add(desk.personal, monday(15), 30)
    try desk.engine.start(desk.acme, minutes: 60, at: monday(9))
    try desk.engine.extend(by: 15, at: monday(9, 30))
    try desk.engine.switchTo(desk.globex, at: monday(10))
    try desk.engine.end(at: monday(10, 30))

    let all = try blocks(desk.context)
    #expect(blockLines(all) == ["Acme 9:00+75", "Globex 10:00+45", "Personal 15:00+30"])
    #expect(all.allSatisfy { $0.keptPlannedStart == nil && $0.keptPlannedMinutes == nil && $0.keptPlan == nil })
    #expect(planned.state == .planned)
}

@Test func `a started block is drawn at its kept plan, a missed one at its planned time, a removed one not`() throws {
    let desk = try pastMonday()

    let plan = try mondayPlan(desk)

    #expect(planLines(plan) == ["Acme 7 11:00–7 12:00", "Globex 7 15:00–7 15:45 missed"])
    #expect(plan.blocks.map(\.block.state) == [.done, .planned])
    #expect(plan.bounds == DateInterval(start: monday(0), end: tuesday(0)))
    #expect(plan.workingDay == DateInterval(start: monday(9), end: monday(17)))
    #expect(plan.compares)
}

@Test func `a late block, a longer one and time with no plan give the hand-counted numbers`() throws {
    let desk = try pastMonday()

    let plan = try mondayPlan(desk)

    // Acme: 30 min work and a 30 min meeting with no block, and 75 min in a block planned for 60.
    // Globex: 30 min in a block started by hand, and a block of 45 min missed. Personal: removed, so absent.
    // Unplanned: the 30 min of Acme's work with no block and the 30 min of Globex's block by hand.
    #expect(comparisonLines(plan.comparison) == ["Acme 135/60", "Globex 30/45", "unplanned 60"])
}

@Test func `done is History's Work column for the same day and workspace, breaks left out`() throws {
    let desk = try pastMonday()
    let log = try mondayLog(desk)

    let plan = try mondayPlan(desk)

    let work = Dictionary(uniqueKeysWithValues: RangeTotals.tally([log]).totals.map {
        ($0.workspace.name, $0.time.work)
    })
    #expect(work["Acme"] == mins(135))
    for time in plan.comparison.workspaces {
        #expect(time.done == work[time.workspace.name] ?? 0, "\(time.workspace.name)")
    }
    #expect(plan.comparison.workspaces.count == work.count)
}

@Test func `meetings and breaks are never unplanned, and a block started by hand always is`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(9), monday(10), kind: .meeting)
    try insert(desk.context, desk.acme, monday(10), monday(10, 15), kind: .break)
    try insert(desk.context, desk.globex, monday(10, 15), monday(10, 45))
    try desk.engine.start(desk.personal, minutes: 20, at: monday(11))
    _ = try desk.engine.settle(at: monday(11, 20))
    try desk.stored(desk.acme, monday(15), 30)

    let plan = try mondayPlan(desk)

    #expect(comparisonLines(plan.comparison) == ["Acme 60/30", "Globex 30/0", "Personal 20/0", "unplanned 50"])
}

@Test func `planned time per workspace counts each moment once and only inside the day`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10), 60)
    try desk.stored(desk.acme, monday(10, 30), 60)
    try desk.stored(desk.globex, monday(10), 60)
    // Planned across midnight on both ends of the day: only the part inside Monday counts.
    try desk.stored(desk.personal, local(12, 6, 23, 30), 60)
    try desk.stored(desk.personal, monday(23, 30), 60)
    // Ending at Monday's midnight and starting at Tuesday's: not on Monday's plan.
    try desk.stored(desk.globex, local(12, 6, 22), 120)
    try desk.stored(desk.globex, tuesday(0), 30)

    let plan = try mondayPlan(desk)

    #expect(planLines(plan).sorted() == [
        "Acme 7 10:00–7 11:00 missed", "Acme 7 10:30–7 11:30 missed", "Globex 7 10:00–7 11:00 missed",
        "Personal 6 23:30–7 0:30 missed", "Personal 7 23:30–8 0:30 missed",
    ])
    let starts = plan.blocks.map(\.interval.start)
    #expect(starts == starts.sorted())
    #expect(comparisonLines(plan.comparison) == ["Acme 0/90", "Globex 0/60", "Personal 0/60", "unplanned 0"])
}

@Test func `a kept plan overlapping a missed block of the same workspace counts their moments once`() throws {
    let desk = try Desk()
    let started = try desk.add(desk.acme, monday(11), 60)
    // Stored as it is, since the plan would not take a block over another.
    try desk.stored(desk.acme, monday(11, 30), 60)
    try desk.engine.start(planned: started, at: monday(11, 30))
    _ = try desk.engine.settle(at: monday(12, 30))

    let plan = try mondayPlan(desk)

    #expect(planLines(plan) == ["Acme 7 11:00–7 12:00", "Acme 7 11:30–7 12:30 missed"])
    // Started late with no work before, it ran 11:30–12:00, to its planned end.
    #expect(comparisonLines(plan.comparison) == ["Acme 30/90", "unplanned 0"])
}

@Test func `a day compares only once it is over`() throws {
    let desk = try pastMonday()

    #expect(try !mondayPlan(desk, at: monday(18)).compares)
    #expect(try !mondayPlan(desk, at: tuesday(0).addingTimeInterval(-1)).compares)
    #expect(try mondayPlan(desk, at: tuesday(0)).compares)
    #expect(try mondayPlan(desk, at: local(12, 20, 12)).compares)
}

@Test func `a day with no plan does not compare, and History shows it as before`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(9), monday(11))
    try desk.engine.start(desk.globex, minutes: 30, at: monday(13))
    _ = try desk.engine.settle(at: monday(13, 30))

    let plan = try mondayPlan(desk)

    #expect(plan.blocks.isEmpty)
    #expect(!plan.compares)
}

@Test func `a day off as a whole is left out of the comparison, and keeps its blocks`() throws {
    let desk = try pastMonday()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)

    let plan = try mondayPlan(desk)

    #expect(!plan.compares)
    #expect(planLines(plan) == ["Acme 7 11:00–7 12:00", "Globex 7 15:00–7 15:45 missed"])
}

@Test func `a day off for one workspace still compares, as does a whole day off he worked anyway`() throws {
    let acmeOff = try pastMonday()
    try acmeOff.timeOff.takeDayOff(monday(12), in: prague, for: acmeOff.acme)
    #expect(try mondayPlan(acmeOff).compares)

    let workedAnyway = try pastMonday()
    try workedAnyway.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    try workedAnyway.timeOff.markWorkedAnyway(onlyMark(workedAnyway.offDay()))
    #expect(try mondayPlan(workedAnyway).compares)
}

@Test func `every workspace planned off by hand, with no calendar, is a whole day off`() throws {
    let desk = try pastMonday()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.globex)
    let day = desk.day(choices: CalendarChoices([]))

    let plan = try PastPlan(day, log: mondayLog(desk), workingHours: nineToFive, in: desk.context, now: tuesday(9))

    #expect(!plan.compares)
}
