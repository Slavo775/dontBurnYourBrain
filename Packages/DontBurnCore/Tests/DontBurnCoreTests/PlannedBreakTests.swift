@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: a planned break, such as lunch, is its own item on the day plan.
// The plan's rules for blocks hold for it, and starting it starts a break with
// nothing running, of its planned length counted from the start, which is
// never stored as time. Monday in Prague, planned at 8:00 unless said.

// MARK: - Planning a break

@Test func `a break is planned with its name trimmed, apart from the blocks, and read in another context`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 60)

    let lunch = try desk.addBreak(monday(12), 60, "  Lunch \n")
    try desk.addBreak(monday(16), 15, "")
    let plan = try desk.dayPlan(at: morning)

    #expect(lunch.note == "Lunch")
    #expect(blockLines(plan.blocks) == ["Acme 9:00+60"])
    #expect(breakLines(plan.breaks) == ["Lunch 12:00+60", "- 16:00+15"])
    #expect(!plan.isEmpty)
    #expect(try breakLines(DayPlan(mondayMeetings, in: desk.restarted().context, now: morning).breaks)
        == ["Lunch 12:00+60", "- 16:00+15"])
    // A break names no workspace, so no workspace's block count changes.
    #expect(desk.acme.blocks?.count == 1)
    #expect(try blocks(desk.context).count == 1)
}

@Test func `with nothing planned the plan is empty, and a break alone makes it not empty`() throws {
    let desk = try Desk()
    #expect(try desk.dayPlan(at: morning).isEmpty)

    try desk.addBreak(monday(12), 60)

    #expect(try !desk.dayPlan(at: morning).isEmpty)
    #expect(try desk.dayPlan(at: morning).blocks.isEmpty)
}

@Test func `a break moves, changes its length, start and name, and keeps what was not changed`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    try desk.planner.move(lunch, to: monday(12, 30), on: mondayMeetings, now: morning)
    #expect(breakLine(lunch) == "Lunch 12:30+60")
    try desk.planner.changeLength(of: lunch, to: 45, on: mondayMeetings, now: morning)
    #expect(breakLine(lunch) == "Lunch 12:30+45")
    var draft = PlanDraft(lunch)
    #expect(draft.isBreak)
    #expect(draft.workspace == nil)
    draft.start = monday(13)
    draft.minutes = 30
    draft.name = " Siesta "
    try desk.planner.change(lunch, to: draft, on: mondayMeetings, now: morning)

    #expect(try breakLines(desk.storedBreaks()) == ["Siesta 13:00+30"])
}

@Test func `a break is refused where a meeting, a planned block, another break or the running block lies`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(12), 60)
    try desk.addBreak(monday(15), 60)
    try desk.engine.start(desk.globex, minutes: 60, at: morning)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try desk.addBreak(monday(10, 30), 30)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12), monday(13))))) {
        try desk.addBreak(monday(12, 30), 60)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(15), monday(16))))) {
        try desk.addBreak(monday(15, 30), 30)
    }
    #expect(throws: DayPlanError.inTheWay(.runningBlock(stretch(morning, monday(9))))) {
        try desk.addBreak(monday(8, 30), 30)
    }
    // Touching is not overlapping.
    try desk.addBreak(monday(13), 60, "Walk")
    #expect(try breakLines(desk.storedBreaks()) == ["Walk 13:00+60", "Lunch 15:00+60"])
}

@Test func `a block is refused onto a planned break, and a break moved or stretched onto a block too`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.add(desk.acme, monday(13), 60)

    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(12), monday(13))))) {
        try desk.add(desk.globex, monday(11, 45), 30)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(13), monday(14))))) {
        try desk.planner.move(lunch, to: monday(12, 15), on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(13), monday(14))))) {
        try desk.planner.changeLength(of: lunch, to: 75, on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try desk.planner.move(lunch, to: monday(10, 45), on: mondayMeetings, now: morning)
    }
    #expect(try breakLines(desk.storedBreaks()) == ["Lunch 12:00+60"])
    #expect(try blockLines(desk.dayPlan(at: morning).blocks) == ["Acme 13:00+60"])
}

@Test func `a break never starts in the past, never ends there by a change, and stays inside its day`() throws {
    let desk = try Desk()

    #expect(throws: DayPlanError.breakStartInPast) { try desk.addBreak(monday(7, 45), 30) }
    #expect(throws: DayPlanError.breakOutsideDay) { try desk.addBreak(monday(23, 30), 60) }
    #expect(throws: DayPlanError.breakInvalidMinutes) { try desk.addBreak(monday(12), 0) }
    let early = try desk.addBreak(monday(8, 15), 60)

    // At 8:30 it has started on the plan: a length to 8:30 ends in the past, a start before now is past.
    #expect(throws: DayPlanError.breakEndInPast) {
        try desk.planner.changeLength(of: early, to: 15, on: mondayMeetings, now: monday(8, 30))
    }
    #expect(throws: DayPlanError.breakStartInPast) {
        try desk.planner.move(early, to: monday(8), on: mondayMeetings, now: monday(8, 30))
    }
    try desk.planner.changeLength(of: early, to: 30, on: mondayMeetings, now: monday(8, 30))
    // A start left as it was may have passed, so a new name alone is kept.
    var draft = PlanDraft(early)
    draft.name = "Coffee"
    try desk.planner.change(early, to: draft, on: mondayMeetings, now: monday(8, 30))
    #expect(try breakLines(desk.storedBreaks()) == ["Coffee 8:15+30"])
}

@Test func `a break moved, resized or changed is refused in a break's words, and nothing changes`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    func changed(_ start: Date, _ minutes: Int, now: Date = morning) throws {
        var draft = PlanDraft(lunch)
        draft.start = start
        draft.minutes = minutes
        try desk.planner.change(lunch, to: draft, on: mondayMeetings, now: now)
    }

    #expect(throws: DayPlanError.breakOutsideDay) {
        try desk.planner.move(lunch, to: monday(23, 30), on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.breakInvalidMinutes) {
        try desk.planner.changeLength(of: lunch, to: 0, on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.breakOutsideDay) {
        try desk.planner.changeLength(of: lunch, to: 12 * 60 + 1, on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.breakStartInPast) { try changed(monday(7, 45), 60) }
    #expect(throws: DayPlanError.breakInvalidMinutes) { try changed(monday(12), 0) }
    #expect(throws: DayPlanError.breakOutsideDay) { try changed(monday(23, 30), 60) }
    // At 12:30 it has started on the plan: a length to 12:30 ends in the past.
    #expect(throws: DayPlanError.breakEndInPast) { try changed(monday(12), 30, now: monday(12, 30)) }
    #expect(try breakLines(desk.storedBreaks()) == ["Lunch 12:00+60"])
}

@Test func `a break removed here or in another context is no longer planned for any change`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    let other = desk.restarted().context

    try DayPlanner(context: other).remove(foundBreak(lunch, in: other))

    #expect(throws: DayPlanError.breakNotPlanned) {
        try desk.planner.move(lunch, to: monday(12, 30), on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.breakNotPlanned) {
        try desk.planner.changeLength(of: lunch, to: 30, on: mondayMeetings, now: morning)
    }
    #expect(throws: DayPlanError.breakNotPlanned) { try desk.planner.remove(lunch) }
    #expect(throws: DayPlanError.breakNotPlanned) { try desk.engine.start(plannedBreak: lunch, at: monday(12)) }
    #expect(try plannedBreaks(desk.restarted().context).isEmpty)
}

@Test func `a draft adds a break or a block, and a block with no workspace is refused`() throws {
    let desk = try Desk()
    let breakDraft = PlanDraft(
        isBreak: true, start: monday(12), minutes: 60, workspace: desk.acme, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: "Lunch",
    )
    var blockDraft = breakDraft
    blockDraft.isBreak = false
    blockDraft.start = monday(15)

    let added = try desk.planner.add(breakDraft, on: mondayMeetings, now: morning)
    try desk.planner.add(blockDraft, on: mondayMeetings, now: morning)
    blockDraft.workspace = nil
    blockDraft.start = monday(16)

    #expect(itemLine(added) == "Lunch 12:00+60")
    #expect(throws: DayPlanError.noWorkspace) { try desk.planner.add(blockDraft, on: mondayMeetings, now: morning) }
    // A break's draft names no workspace, even when one was set before switching the kind.
    #expect(try breakLines(desk.storedBreaks()) == ["Lunch 12:00+60"])
    #expect(try blockLines(desk.dayPlan(at: morning).blocks) == ["Acme 15:00+60"])
}

@Test func `a planned item reads its start, length, time, due and missed as a block or a break`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(9), 60)
    let lunch = try desk.addBreak(monday(12), 60)
    let items = [PlannedItem.block(block), .plannedBreak(lunch)]

    #expect(items.map(\.plannedStart) == [monday(9), monday(12)])
    #expect(items.map(\.plannedMinutes) == [60, 60])
    #expect(items.map(\.plannedInterval) == [stretch(monday(9), monday(10)), stretch(monday(12), monday(13))])
    #expect(items.map { $0.isDue(at: monday(12, 30)) } == [false, true])
    // The block is missed after its end. A break never is: it stays on the plan, not due.
    #expect(items.map { $0.isMissed(at: monday(14)) } == [true, false])
    #expect(!lunch.isDue(at: monday(13)))
    #expect(!lunch.isDue(at: monday(11, 59)))
    #expect(Set(items.map(\.id)).count == 2)
}

// MARK: - Starting a planned break

@Test func `a due break starts with nothing running as a break of its length from now, marked started`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))

    #expect(started.start == monday(12, 5))
    #expect(started.end == monday(13, 5))
    #expect(lunch.state == .done)
    #expect(!lunch.isDue(at: monday(12, 6)))
    #expect(try desk.engine.settle(at: monday(12, 6)) == .idle)
    // Never stored as time: no entry, no block.
    #expect(try entries(desk.context).isEmpty)
    #expect(try blocks(desk.context).isEmpty)
    // It stays on the plan, marked, in another context too.
    #expect(try breakLines(DayPlan(mondayMeetings, in: desk.restarted().context, now: monday(12, 6)).breaks)
        == ["Lunch 12:00+60 started"])
}

@Test func `a break started early from the plan counts its length from that moment`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(11, 50))

    #expect(started.start == monday(11, 50))
    #expect(started.end == monday(12, 50))
    #expect(lunch.state == .done)
}

@Test func `with a block running, starting the break ends the block at that moment, then the break runs`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.engine.start(desk.acme, minutes: 120, at: monday(11))

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12))

    #expect(try desk.engine.runningBlock() == nil)
    #expect(try blocks(desk.context).map(\.state) == [.done])
    #expect(try entries(desk.context).map(\.end) == [monday(12)])
    #expect(started.start == monday(12))
    #expect(started.end == monday(13))
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a break started already is refused and what runs meanwhile goes on`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))
    // The break ended early, at 12:20, and he went back to work.
    try desk.engine.start(desk.acme, minutes: 60, at: monday(12, 20))

    #expect(throws: DayPlanError.breakNotPlanned) { try desk.engine.start(plannedBreak: lunch, at: monday(12, 25)) }
    #expect(try desk.engine.runningBlock()?.workspace === desk.acme)
    #expect(try entries(desk.context).map(\.end) == [nil])
    #expect(lunch.state == .done)
}

@Test func `a break started in another context, as from a stale snapshot, is refused here`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    // This context read the plan before the other one started the break.
    #expect(lunch.isDue(at: monday(12, 5)))
    let (other, otherContext) = desk.restarted()

    _ = try other.start(plannedBreak: foundBreak(lunch, in: otherContext), at: monday(12, 5))

    #expect(throws: DayPlanError.breakNotPlanned) { try desk.engine.start(plannedBreak: lunch, at: monday(12, 6)) }
    #expect(try foundBreak(lunch, in: desk.restarted().context).state == .done)
}

@Test func `a break of no length or longer than a break may last is refused before anything changes`() throws {
    let desk = try Desk()
    let none = try desk.storedBreak(monday(12), 0)
    let endless = try desk.storedBreak(monday(13), 24 * 60 + 1)
    try desk.engine.start(desk.acme, minutes: 60, at: monday(11, 30))

    #expect(throws: TimerEngineError.invalidMinutes) { try desk.engine.start(plannedBreak: none, at: monday(12)) }
    #expect(throws: TimerEngineError.invalidMinutes) { try desk.engine.start(plannedBreak: endless, at: monday(12)) }
    #expect(none.state == .planned)
    #expect(endless.state == .planned)
    #expect(try desk.engine.runningBlock()?.workspace === desk.acme)
    // A whole day is the longest a break may last.
    let day = try desk.storedBreak(monday(14), 24 * 60)
    #expect(try desk.engine.start(plannedBreak: day, at: monday(14)).end == monday(14).addingTimeInterval(86400))
}

@Test func `a break removed while the break it started runs leaves that break as it is`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))

    try desk.planner.remove(lunch)

    #expect(try desk.storedBreaks().isEmpty)
    // The break is the caller's, never stored, so nothing ends it.
    #expect(started.timeLeft(at: monday(12, 35)) == 30 * 60)
    #expect(!started.isOver(at: monday(13)))
    #expect(started.isOver(at: monday(13, 5)))
}
