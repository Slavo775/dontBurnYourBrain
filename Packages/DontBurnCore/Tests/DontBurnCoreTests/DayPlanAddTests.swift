@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: adding a planned block, checked against the meetings, the
// running block, the other planned blocks, the moment of the change and the
// day it is planned on. A refused block stores nothing.

// MARK: - What a planned block holds

@Test func `a block planned in a gap is stored as planned with its workspace, start and length`() throws {
    let desk = try Desk()

    let block = try desk.planner.add(desk.acme, at: monday(11), minutes: 90, on: mondayMeetings, now: morning)

    #expect(block.state == .planned)
    #expect(blockLine(block) == "Acme 11:00+90")
    #expect(try blockLines(desk.dayPlan(at: morning).blocks) == ["Acme 11:00+90"])
    #expect(!desk.context.hasChanges)
}

@Test func `a planned block never runs: nothing starts and no entry is made, even at its start`() throws {
    let desk = try Desk()

    try desk.add(desk.acme, monday(11), 60)

    #expect(try desk.engine.settle(at: monday(11, 30)) == .idle)
    #expect(try desk.engine.runningBlock() == nil)
    #expect(try entries(desk.context).isEmpty)
}

@Test func `a block planned without a length takes its workspace's default length`() throws {
    let desk = try Desk()

    let globex = try desk.planner.add(desk.globex, at: monday(11), on: mondayMeetings, now: morning)
    let personal = try desk.planner.add(desk.personal, at: monday(12), on: mondayMeetings, now: morning)
    let acme = try desk.planner.add(desk.acme, at: monday(15), on: mondayMeetings, now: morning)

    #expect(blockLines([globex, personal, acme]) == ["Globex 11:00+45", "Personal 12:00+25", "Acme 15:00+60"])
}

@Test func `a planned block may name a project, an issue and a rhythm`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try FocusPreset.seedDefaults(into: desk.context)
    let fifty = try desk.seededPreset("50/10")

    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, issue: issue412,
        rhythm: .preset(fifty), on: mondayMeetings, now: morning,
    )

    #expect(block.project === issueDesk.webShop)
    #expect(block.issueLink?.key == "ACM-412")
    #expect(block.focusPreset === fifty)
    #expect(rhythmCopy(of: block) == [50, 10, 0, 0])
    #expect(block.state == .planned)
    #expect(try entries(desk.context).isEmpty)
}

@Test func `the rhythm is settled when the block is planned, so a later change of the default leaves it`() throws {
    let desk = try Desk()
    let pomodoro = try desk.acmeFollowsSeeded("25/5")

    let byDefault = try desk.add(desk.acme, monday(11), 60)
    let without = try desk.planner.add(
        desk.acme, at: monday(12), minutes: 60, rhythm: .none, on: mondayMeetings, now: morning,
    )
    desk.acme.focusPreset = try desk.seededPreset("50/10")
    try desk.context.save()

    #expect(byDefault.focusPreset === pomodoro)
    #expect(rhythmCopy(of: byDefault) == [25, 5, 15, 4])
    #expect(without.focusPreset == nil)
    #expect(rhythmCopy(of: without) == [0, 0, 0, 0])
}

@Test func `a block for another workspace's project, an untracked project or an unfit issue is refused`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    func add(_ workspace: Workspace, _ project: Project, _ issue: DontBurnCore.Issue? = nil) throws {
        try desk.planner.add(
            workspace, at: monday(11), minutes: 60, project: project, issue: issue, on: mondayMeetings, now: morning,
        )
    }

    #expect(throws: ProjectAssignmentError.otherWorkspace) { try add(desk.globex, issueDesk.webShop) }
    #expect(throws: ProjectAssignmentError.notTimeTracked) { try add(desk.personal, issueDesk.reading) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try add(desk.acme, issueDesk.webShop, card31) }

    #expect(try blocks(desk.context).isEmpty)
    #expect(try linkCount(desk.context) == 0)
}

// MARK: - Length, the moment and the day

@Test func `a length of zero minutes or less is refused`() throws {
    let desk = try Desk()

    for minutes in [0, -30] {
        #expect(throws: DayPlanError.invalidMinutes) { try desk.add(desk.acme, monday(11), minutes) }
    }

    #expect(try blocks(desk.context).isEmpty)
}

@Test func `a block may start at the moment it is planned, but not a second before it`() throws {
    let desk = try Desk()

    #expect(throws: DayPlanError.startInPast) { try desk.add(desk.acme, monday(11) - 1, 30, now: monday(11)) }
    #expect(throws: DayPlanError.startInPast) { try desk.add(desk.acme, monday(9), 30, now: monday(11)) }
    try desk.add(desk.acme, monday(11), 30, now: monday(11))

    #expect(try blockLines(blocks(desk.context)) == ["Acme 11:00+30"])
}

@Test func `a block must lie inside the day it is planned on, from its midnight to the next`() throws {
    let desk = try Desk()
    let sunday = local(12, 6, 20)

    for start in [local(12, 6, 23), local(12, 6, 23, 30), monday(23, 30), tuesday(9)] {
        #expect(throws: DayPlanError.outsideDay) { try desk.add(desk.acme, start, 60, now: sunday) }
    }
    try desk.add(desk.acme, monday(0), 60, now: sunday)
    try desk.add(desk.globex, monday(23), 60, now: sunday)

    #expect(try blockLines(blocks(desk.context)) == ["Acme 0:00+60", "Globex 23:00+60"])
}

// MARK: - What is in the way

@Test func `a block over a meeting is refused, naming the meeting by its times and never by its title`() throws {
    let desk = try Desk()
    let weekly = DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))

    #expect(throws: weekly) { try desk.add(desk.acme, monday(10, 30), 60) }
    #expect(throws: weekly) { try desk.add(desk.acme, monday(9, 30), 60) }
    #expect(throws: weekly) { try desk.add(desk.acme, monday(10, 15), 15) }
    #expect(throws: weekly) { try desk.add(desk.globex, monday(9), 180) }
    let error = #expect(throws: DayPlanError.self) { try desk.add(desk.globex, monday(13, 45), 30) }

    #expect(error == .inTheWay(.meeting(stretch(monday(14), monday(14, 30)))))
    #expect(!String(reflecting: error).contains("Globex sync"))
    #expect(try blocks(desk.context).isEmpty)
}

@Test func `a block that only touches a meeting, before or after it, is accepted`() throws {
    let desk = try Desk()

    try desk.add(desk.acme, monday(9), 60)
    try desk.add(desk.globex, monday(11), 180)
    try desk.add(desk.personal, monday(14, 30), 30)

    #expect(try blockLines(desk.dayPlan(at: morning).blocks) == [
        "Acme 9:00+60", "Globex 11:00+180", "Personal 14:30+30",
    ])
}

@Test func `a block over another planned block is refused, naming that block's times`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let inTheWay = DayPlanError.inTheWay(.plannedBlock(stretch(monday(11), monday(12))))

    #expect(throws: inTheWay) { try desk.add(desk.globex, monday(11, 30), 60) }
    #expect(throws: inTheWay) { try desk.add(desk.globex, monday(11, 15), 15) }
    #expect(throws: inTheWay) { try desk.add(desk.globex, monday(11), 120) }
    try desk.add(desk.globex, monday(12), 45)

    #expect(try blockLines(blocks(desk.context)) == ["Acme 11:00+60", "Globex 12:00+45"])
}

@Test func `a block over the running block is refused, naming its time as the engine counts it`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, at: monday(11))
    let now = monday(11, 10)

    #expect(throws: DayPlanError.inTheWay(.runningBlock(stretch(monday(11), monday(12))))) {
        try desk.add(desk.globex, monday(11, 30), 45, now: now)
    }
    try desk.add(desk.globex, monday(12), 45, now: now)

    #expect(try blockLines(desk.dayPlan(at: now).blocks) == ["Globex 12:00+45"])
}

@Test func `a pause moves the running block's end later, and a block planned after it keeps clear`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, at: monday(11))
    try desk.engine.pause(at: monday(11, 30))
    let now = monday(11, 45)

    #expect(try desk.dayPlan(at: now).running == stretch(monday(11), monday(12, 15)))
    #expect(throws: DayPlanError.inTheWay(.runningBlock(stretch(monday(11), monday(12, 15))))) {
        try desk.add(desk.globex, monday(12), 45, now: now)
    }
    try desk.add(desk.globex, monday(12, 15), 45, now: now)
}

@Test func `the meeting in the way is named first, then the running block, then a planned block`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(13), 60)
    try desk.engine.start(desk.acme, minutes: 60, at: monday(12, 30))
    let now = monday(12, 40)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(14), monday(14, 30))))) {
        try desk.add(desk.personal, monday(12, 45), 120, now: now)
    }
    #expect(throws: DayPlanError.inTheWay(.runningBlock(stretch(monday(12, 30), monday(13, 30))))) {
        try desk.add(desk.personal, monday(12, 45), 60, now: now)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(13), monday(14))))) {
        try desk.add(desk.personal, monday(13, 30), 30, now: now)
    }
}

@Test func `with no calendar nothing but blocks is in the way, and the summary has no meeting time`() throws {
    let desk = try Desk()
    let noCalendar = meetingDay([])

    try desk.add(desk.acme, monday(10), 60, on: noCalendar)

    let summary = try desk.dayPlan(noCalendar, at: morning).summary(of: nineToFive.interval(on: noCalendar, in: prague))
    #expect(summary.meetings == 0)
    #expect(summary.unplanned == mins(420))
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
}
