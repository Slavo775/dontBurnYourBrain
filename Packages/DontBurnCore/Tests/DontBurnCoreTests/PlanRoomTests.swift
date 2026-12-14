@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #207: where a counted meeting makes room, see ``PlanRoomFixture``.

// MARK: - Cutting

@MainActor
@Test func `a meeting inside a block splits it, its copy keeps the details, and both remember the original`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try FocusPreset.seedDefaults(into: issueDesk.context)
    let fifty = try desk.seededPreset("50/10")
    let block = try desk.planner.add(
        desk.acme, at: monday(10), minutes: 120, project: issueDesk.webShop, issue: issue412,
        rhythm: .preset(fifty), on: desk.day(), now: morning,
    )
    block.note = "Checkout redesign"
    try desk.context.save()

    let adjustment = try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11))])

    #expect(try desk.roomLines() == ["Acme 10:00+30 of 10:00+120 for K", "Acme 11:00+60 of 10:00+120 for K"])
    let copy = try #require(try desk.dayPlan(desk.day(), at: morning).blocks.last)
    #expect(copy.id != block.id)
    #expect([block, copy].allSatisfy { $0.roomOriginalID == block.id })
    #expect(copy.workspace === desk.acme)
    #expect(copy.project === issueDesk.webShop)
    #expect(copy.issueLink?.issue == issue412)
    #expect(copy.issueLink?.trackerAccount === issueDesk.jira)
    #expect(copy.issueLink !== block.issueLink)
    #expect(copy.focusPreset === fifty)
    #expect(rhythmCopy(of: copy) == [50, 10, 0, 0])
    #expect(copy.note == "Checkout redesign")
    #expect(adjustment?.meetings == [stretch(monday(10, 30), monday(11))])
}

@MainActor
@Test func `a meeting over a block's end shortens it, and one over its start starts it later`() throws {
    let atEnd = try Desk()
    try atEnd.plan(atEnd.acme, monday(10), 120)
    let atStart = try Desk()
    try atStart.plan(atStart.acme, monday(10), 120)

    try atEnd.makeRoom([roomMeeting("K", monday(11, 30), monday(12, 30))])
    try atStart.makeRoom([roomMeeting("K", monday(9, 30), monday(10, 30))])

    #expect(try atEnd.roomLines() == ["Acme 10:00+90 of 10:00+120 for K"])
    #expect(try atStart.roomLines() == ["Acme 10:30+90 of 10:00+120 for K"])
}

@MainActor
@Test func `a meeting over two blocks cuts each, and each part remembers its own original`() throws {
    let desk = try Desk()
    let acme = try desk.plan(desk.acme, monday(10), 60)
    let globex = try desk.plan(desk.globex, monday(11), 60)

    let adjustment = try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11, 30))])

    #expect(try desk.roomLines() == ["Acme 10:00+30 of 10:00+60 for K", "Globex 11:30+30 of 11:00+60 for K"])
    #expect(acme.roomOriginalID == acme.id)
    #expect(globex.roomOriginalID == globex.id)
    #expect(adjustment?.meetings == [stretch(monday(10, 30), monday(11, 30))])
}

@MainActor
@Test func `a planned break under a meeting makes room as a block does and keeps its name`() throws {
    let desk = try Desk()
    try desk.planBreak(monday(12), 60)

    try desk.makeRoom([roomMeeting("K", monday(12, 15), monday(12, 30))])

    #expect(try desk.roomLines() == ["Break 12:00+15 of 12:00+60 for K", "Break 12:30+30 of 12:00+60 for K"])
    #expect(try desk.dayPlan(desk.day(), at: morning).breaks.map(\.note) == ["Lunch", "Lunch"])
}

@MainActor
@Test func `a part shorter than 15 minutes is dropped, and one of exactly 15 stays`() throws {
    let before = try Desk()
    try before.plan(before.acme, monday(10), 120)
    let after = try Desk()
    try after.plan(after.acme, monday(10), 120)
    let exact = try Desk()
    try exact.plan(exact.acme, monday(10), 120)

    try before.makeRoom([roomMeeting("K", monday(10, 10), monday(10, 30))])
    try after.makeRoom([roomMeeting("K", monday(11), monday(11, 50))])
    try exact.makeRoom([roomMeeting("K", monday(10, 15), monday(11, 45))])

    #expect(try before.roomLines() == ["Acme 10:30+90 of 10:00+120 for K"])
    #expect(try after.roomLines() == ["Acme 10:00+60 of 10:00+120 for K"])
    #expect(try exact.roomLines() == ["Acme 10:00+15 of 10:00+120 for K", "Acme 11:45+15 of 10:00+120 for K"])
}

@MainActor
@Test func `two meetings in one block cut it in three, each part remembering both`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)

    let adjustment = try desk.makeRoom([
        roomMeeting("K1", monday(10, 30), monday(10, 45)), roomMeeting("K2", monday(11, 15), monday(11, 30)),
    ])

    #expect(try desk.roomLines() == [
        "Acme 10:00+30 of 10:00+120 for K1,K2", "Acme 10:45+30 of 10:00+120 for K1,K2",
        "Acme 11:30+30 of 10:00+120 for K1,K2",
    ])
    #expect(adjustment?.meetings == [stretch(monday(10, 30), monday(10, 45)), stretch(monday(11, 15), monday(11, 30))])
}

// MARK: - Hidden

@MainActor
@Test func `a block meetings take whole is hidden, its record kept, and is in no reader of the plan`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 60)
    try desk.planBreak(monday(12), 30)

    try desk.makeRoom([roomMeeting("K", monday(10, 10), monday(11)), roomMeeting("L", monday(12), monday(12, 30))])

    #expect(try desk.roomLines() == [
        "Acme 10:00+60 hidden of 10:00+60 for K", "Break 12:00+30 hidden of 12:00+30 for L",
    ])
    #expect(!block.isPlanned)
    for now in [morning, monday(10, 5), monday(10, 30)] {
        let plan = try desk.dayPlan(desk.day(), at: now)
        #expect(plan.isEmpty)
        #expect(plan.due == nil)
        #expect(plan.missed.isEmpty)
    }
    let summary = try PlanningDay(desk.day(), workingHours: nineToFive, in: desk.context, now: morning).summary()
    #expect(summary.planned == 0)
    #expect(summary.breaks == 0)
    #expect(throws: DayPlanError.notPlanned) {
        try desk.engine.start(planned: block, at: monday(10))
    }
    let log = try DayLog(day: monday(0), in: desk.context, now: tuesday(9), calendar: prague)
    let history = try PastPlan(desk.day(), log: log, workingHours: nineToFive, in: desk.context, now: tuesday(9))
    #expect(history.blocks.isEmpty)
}

// MARK: - Left alone

@MainActor
@Test func `the running block is never cut, and a planned block after it still makes room`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 60)
    try desk.plan(desk.globex, monday(11), 60)
    let due = try #require(try desk.dayPlan(desk.day(), at: monday(10)).blocks.first)
    try desk.engine.start(planned: due, at: monday(10))

    try desk.makeRoom([roomMeeting("K", monday(10, 15), monday(11, 30))], at: monday(10, 20))

    #expect(try desk.roomLines() == ["Acme 10:00+60 running", "Globex 11:30+30 of 11:00+60 for K"])
}

@MainActor
@Test func `a missed block, a meeting slot and an item a meeting does not touch are left as they are`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(9), 60)
    try desk.plan(desk.globex, monday(13), 60)
    let slot = TimeBlock(.meeting, plannedStart: monday(14), plannedMinutes: 60, note: "")
    slot.workspace = desk.acme
    desk.context.insert(slot)
    try desk.context.save()

    let adjustment = try desk.makeRoom(
        [roomMeeting("K", monday(9, 15), monday(9, 45)), roomMeeting("L", monday(14, 15), monday(14, 45))],
        at: monday(10, 30),
    )

    #expect(adjustment == nil)
    #expect(try desk.roomLines() == ["Acme 9:00+60", "Globex 13:00+60", "Acme 14:00+60"])
    #expect(slot.kind == .meeting)
}

@MainActor
@Test(arguments: [
    roomMeeting("K", monday(10, 30), monday(11), answer: .declined),
    roomMeeting("K", monday(10, 30), monday(11), availability: .free, alone: true),
    roomMeeting("K", monday(10, 30), monday(10, 30)),
    roomMeeting("", monday(10, 30), monday(11)),
])
func `a meeting that does not count takes no time`(meeting: CalendarEvent) throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)

    #expect(try desk.makeRoom([meeting]) == nil)
    #expect(try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11))], skips: notGoingMark("K")) == nil)
    #expect(try desk.roomLines() == ["Acme 10:00+120"])
}

@MainActor
@Test func `a meeting on Acme's day off takes no time until he works anyway, and one on a later day counts`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    try desk.planner.add(desk.acme, at: tuesday(10), minutes: 60, on: desk.day(on: tuesday(12)), now: morning)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))

    #expect(try desk.makeRoom([meeting]) == nil)
    #expect(try desk.roomLines() == ["Acme 10:00+120", "Acme 10:00+60"])

    let off = try #require(try desk.offDay([meeting]).marks.first)
    try desk.timeOff.markWorkedAnyway(off)
    try desk.makeRoom([meeting])
    try desk.makeRoom([roomMeeting("L", tuesday(10, 30), tuesday(11))], on: tuesday(12))

    #expect(try desk.roomLines() == [
        "Acme 10:00+30 of 10:00+120 for K", "Acme 11:00+60 of 10:00+120 for K", "Acme 10:00+30 of 10:00+60 for L",
    ])
}

// MARK: - Idempotent

@MainActor
@Test func `making room again for the same meetings changes nothing and saves nothing`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    try desk.makeRoom([meeting])
    let lines = try desk.roomLines()
    // An unsaved change of its own, which a save would take along.
    desk.personal.name = "Personal side"

    #expect(try desk.makeRoom([meeting]) == nil)
    #expect(try desk.makeRoom([meeting], at: monday(9)) == nil)

    #expect(desk.context.hasChanges)
    #expect(try desk.roomLines() == lines)
}

@MainActor
@Test func `with no day to read, nothing runs and nothing changes`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    desk.personal.name = "Personal side"

    #expect(try desk.planner.makeRoom(for: [], now: morning) == nil)
    #expect(desk.context.hasChanges)
    #expect(try desk.roomLines() == ["Acme 10:00+120"])
}

// MARK: - The line

@MainActor
@Test func `the line shows until the earliest meeting it made room for starts`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 60)
    try desk.plan(desk.globex, monday(14), 60)

    let adjustment = try #require(try desk.makeRoom([
        roomMeeting("L", monday(14, 15), monday(14, 30)), roomMeeting("K", monday(10, 30), monday(11)),
    ]))

    #expect(adjustment.meetings.map(\.start) == [monday(10, 30), monday(14, 15)])
    #expect(adjustment.isShown(at: morning))
    #expect(adjustment.isShown(at: monday(10, 29)))
    #expect(!adjustment.isShown(at: monday(10, 30)))
    #expect(!adjustment.isShown(at: monday(12)))
}
