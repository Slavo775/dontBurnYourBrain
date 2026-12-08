@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: reading a day's plan: which block is due and which were missed,
// a conflict stored before, which is reported and never changed, and the
// plan with no planned block at all.

// MARK: - Due and missed

@Test func `a planned block is due from its planned start until its planned end, and missed from then on`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)

    #expect(!block.isDue(at: monday(11) - 1))
    #expect(block.isDue(at: monday(11)))
    #expect(block.isDue(at: monday(12) - 1))
    #expect(!block.isDue(at: monday(12)))
    #expect(!block.isMissed(at: monday(12) - 1))
    #expect(block.isMissed(at: monday(12)))
    #expect(block.isMissed(at: tuesday(9)))
    #expect(try desk.dayPlan(at: monday(11) - 1).due == nil)
    #expect(try desk.dayPlan(at: monday(11)).due === block)
    #expect(try desk.dayPlan(at: monday(12) - 1).missed.isEmpty)
    #expect(try desk.dayPlan(at: monday(12)).due == nil)
    #expect(try blockLines(desk.dayPlan(at: monday(12)).missed) == ["Acme 11:00+60"])
}

@Test func `a missed block stays on the plan, still planned, and reading the plan stores nothing`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)

    let plan = try desk.dayPlan(at: monday(18))
    _ = plan.gaps(in: mondayWorkingDay)
    _ = try plan.summary(of: mondayWorkingDay)

    #expect(blockLines(plan.blocks) == ["Acme 11:00+60"])
    #expect(blockLines(plan.missed) == ["Acme 11:00+60"])
    #expect(!desk.context.hasChanges)
    #expect(try blocks(desk.restarted().context).map(\.stateRaw) == ["planned"])
}

@Test func `of blocks that touch, the next is due at the end of the one before, which is then missed`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 30)
    try desk.add(desk.globex, monday(9, 30), 30)
    try desk.add(desk.personal, monday(11), 30)

    let plan = try desk.dayPlan(at: monday(9, 30))

    #expect(plan.due.map(blockLine) == "Globex 9:30+30")
    #expect(blockLines(plan.missed) == ["Acme 9:00+30"])
    #expect(try blockLines(desk.dayPlan(at: monday(17)).missed) == [
        "Acme 9:00+30", "Globex 9:30+30", "Personal 11:00+30",
    ])
}

@Test func `when stored blocks overlap, the earliest of those due is the one due`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(11, 30), 60)
    try desk.stored(desk.acme, monday(11), 60)

    #expect(try desk.dayPlan(at: monday(11, 45)).due.map(blockLine) == "Acme 11:00+60")
    #expect(try desk.dayPlan(at: monday(12, 15)).due.map(blockLine) == "Globex 11:30+60")
}

@Test func `a block started by hand leaves the planned one planned, in its way, then missed`() throws {
    let desk = try Desk()
    let planned = try desk.add(desk.acme, monday(11), 60)

    try desk.engine.start(desk.acme, minutes: 60, at: monday(11, 5))

    let during = try desk.dayPlan(at: monday(11, 10))
    #expect(planned.state == .planned)
    #expect(try desk.engine.runningBlock() !== planned)
    #expect(during.due === planned)
    #expect(during.obstacle(for: planned) == .runningBlock(stretch(monday(11, 5), monday(12, 5))))
    #expect(try blocks(desk.context).map(\.state) == [.planned, .running])
    #expect(try blockLines(desk.dayPlan(at: monday(12)).missed) == ["Acme 11:00+60"])
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a started, cancelled or unknown block is never due or missed, and not on the plan`() throws {
    let desk = try Desk()
    let started = try desk.add(desk.acme, monday(11), 60)
    let cancelled = try desk.add(desk.globex, monday(15), 45)
    let unknown = try desk.stored(desk.personal, monday(16), 25)
    try desk.engine.start(planned: started, at: monday(11))
    cancelled.state = .cancelled
    unknown.stateRaw = "postponed"
    try desk.context.save()

    for block in [started, cancelled, unknown] {
        for moment in [monday(11, 30), monday(15, 30), monday(16, 10), monday(18)] {
            #expect(!block.isDue(at: moment))
            #expect(!block.isMissed(at: moment))
        }
    }
    #expect(try desk.dayPlan(at: monday(18)).blocks.isEmpty)
    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: unknown, at: monday(16)) }
    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: cancelled, at: monday(16)) }
}

// MARK: - A conflict stored before

@Test func `a meeting moved onto a planned block is reported, and the block is neither moved nor cut`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(13), 60, on: meetingDay([]))
    let moved = meetingDay([calendarEvent("Globex sync", monday(13, 30), monday(14, 30), in: globexProjects)])
    let workingDay = nineToFive.interval(on: moved, in: prague)

    let plan = try desk.dayPlan(moved, at: monday(9))
    let summary = try plan.summary(of: workingDay)

    #expect(plan.obstacle(for: block) == .meeting(stretch(monday(13, 30), monday(14, 30))))
    #expect(blockLines(plan.blocks) == ["Acme 13:00+60"])
    #expect(plan.gaps(in: workingDay) == [stretch(monday(9), monday(13)), stretch(monday(14, 30), monday(17))])
    #expect(summary.meetings == mins(60))
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
    #expect(summary.unplanned == mins(240 + 150))
    #expect(try desk.dayPlan(moved, at: monday(13, 15)).due === block)
    #expect(!desk.context.hasChanges)
    #expect(try blockLines(blocks(desk.restarted().context)) == ["Acme 13:00+60"])
}

@Test func `a plan with a stored conflict still takes other blocks, and the conflict can be fixed by hand`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(13), 60, on: meetingDay([]))
    let moved = meetingDay([calendarEvent("Globex sync", monday(13, 30), monday(14, 30), in: globexProjects)])

    try desk.add(desk.globex, monday(15), 45, on: moved, now: monday(9))
    try desk.planner.changeLength(of: block, to: 30, on: moved, now: monday(9))

    let plan = try desk.dayPlan(moved, at: monday(9))
    #expect(plan.obstacle(for: block) == nil)
    #expect(blockLines(plan.blocks) == ["Acme 13:00+30", "Globex 15:00+45"])
}

@Test func `stored blocks that overlap report each other, and nothing changes them`() throws {
    let desk = try Desk()
    let first = try desk.stored(desk.acme, monday(11), 60)
    let second = try desk.stored(desk.globex, monday(11, 30), 60)

    let plan = try desk.dayPlan(at: morning)

    #expect(plan.obstacle(for: first) == .plannedBlock(stretch(monday(11, 30), monday(12, 30))))
    #expect(plan.obstacle(for: second) == .plannedBlock(stretch(monday(11), monday(12))))
    #expect(blockLines(plan.blocks) == ["Acme 11:00+60", "Globex 11:30+60"])
    #expect(!desk.context.hasChanges)
}

@Test func `a planned block with nothing in its way, or only neighbours that touch it, has no obstacle`() throws {
    let desk = try Desk()
    let before = try desk.add(desk.acme, monday(11), 60)
    let middle = try desk.add(desk.globex, monday(12), 60)
    try desk.add(desk.personal, monday(13), 60)

    let plan = try desk.dayPlan(at: morning)

    #expect(plan.obstacle(for: before) == nil)
    #expect(plan.obstacle(for: middle) == nil)
}

// MARK: - When no block is planned

@Test func `with no planned block every answer of the plan is empty, and only the free time is left`() throws {
    let desk = try Desk()

    let plan = try desk.dayPlan(at: monday(9))
    let summary = try plan.summary(of: mondayWorkingDay)

    #expect(plan.blocks.isEmpty)
    #expect(plan.due == nil)
    #expect(plan.missed.isEmpty)
    #expect(plan.running == nil)
    #expect(summary.workspaces.isEmpty)
    #expect(summary.target == mins(480))
    #expect(summary.meetings == mins(90))
    #expect(summary.unplanned == mins(390))
    #expect(plan.gaps(in: mondayWorkingDay) == mondayMeetings.freeGaps(from: monday(9), to: monday(17)))
}

@Test func `with no planned block the timer works as before, and the plan only shows what it did`() throws {
    let desk = try Desk()

    try desk.engine.start(desk.acme, at: monday(9))
    let status = try desk.engine.settle(at: monday(9, 30))
    try desk.engine.pause(at: monday(9, 40))
    try desk.engine.resume(at: monday(9, 45))

    #expect(status == TimerStatus(state: .working, plannedEnd: monday(10), blockTimeLeft: mins(30), breakTimeLeft: nil))
    let plan = try desk.dayPlan(at: monday(9, 50))
    let summary = try plan.summary(of: mondayWorkingDay)
    #expect(plan.blocks.isEmpty)
    #expect(plan.due == nil)
    #expect(plan.running == stretch(monday(9), monday(10, 5)))
    #expect(summary.workspaces.map(\.workspace.name) == ["Acme"])
    // The running 9:00–10:05 counts whole in Acme's plan column.
    #expect(summary.workspaces.map(\.planned) == [mins(65)])
    #expect(summary.workspaces.map(\.done) == [mins(45)])
    #expect(try desk.engine.settle(at: monday(10, 5)) == .idle)
    try expectHistoryKeepsRules(desk.context)
}
