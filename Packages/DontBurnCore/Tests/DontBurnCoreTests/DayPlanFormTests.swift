@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #133: the step a drag and a key move a planned block by, and the
// block's form, which changes its workspace, project, issue, rhythm, start
// and length at once, checked as adding it is. On Monday 7 December 2026 in
// Prague, around Acme weekly from 10 to 11 and Globex sync from 14 to 14:30.

/// The planned blocks as a new context on the desk's store reads them.
private func storedLines(_ desk: Desk) throws -> [String] {
    try blockLines(blocks(desk.restarted().context))
}

// MARK: - The step

@Test func `a planned block moves and changes its length in quarter hours, and a drag lands on the nearest one`() {
    #expect(DayPlanner.step == 15)
    #expect(DayPlanner.snapped(0) == 0)
    #expect(DayPlanner.snapped(7.4) == 0)
    #expect(DayPlanner.snapped(7.5) == 15)
    #expect(DayPlanner.snapped(22) == 15)
    #expect(DayPlanner.snapped(23) == 30)
    #expect(DayPlanner.snapped(-7.4) == 0)
    #expect(DayPlanner.snapped(-8) == -15)
    #expect(DayPlanner.snapped(-52.6) == -60)
}

// MARK: - The form

@Test func `a draft holds the block as planned, keeping its rhythm, and none for a block with no workspace`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, issue: issue412,
        on: mondayMeetings, now: morning,
    )
    let draft = try #require(PlannedBlockDraft(block))

    #expect(draft.workspace === desk.acme)
    #expect(draft.project === issueDesk.webShop)
    #expect(draft.issue?.key == "ACM-412")
    #expect(draft.rhythm == nil)
    #expect(draft.start == monday(11))
    #expect(draft.minutes == 60)
    #expect(PlannedBlockDraft(TimeBlock(workspace: nil, plannedStart: monday(11), plannedMinutes: 60)) == nil)
}

@Test func `the form changes the start, the length, the project and the issue at once, and keeps the rhythm`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try desk.acmeFollowsSeeded("25/5")
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, issue: issue412,
        on: mondayMeetings, now: morning,
    )
    var draft = try #require(PlannedBlockDraft(block))
    draft.start = monday(15)
    draft.minutes = 90
    draft.project = issueDesk.mobileApp
    draft.issue = nil

    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)

    #expect(try storedLines(desk) == ["Acme 15:00+90"])
    #expect(block.project === issueDesk.mobileApp)
    #expect(block.issueLink == nil)
    #expect(rhythmCopy(of: block) == [25, 5, 15, 4])
    #expect(block.state == .planned)
}

@Test func `a move to another workspace drops the old project and keeps the issue as typed by hand`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, issue: issue412,
        on: mondayMeetings, now: morning,
    )
    var draft = try #require(PlannedBlockDraft(block))
    draft.workspace = desk.globex

    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)

    #expect(block.workspace === desk.globex)
    #expect(block.project == nil)
    #expect(block.issueLink?.key == "ACM-412")
    #expect(block.issueLink?.trackerAccount == nil)
    #expect(block.issueLink?.issue.trackerKind == nil)
    #expect(try storedLines(desk) == ["Globex 11:00+60"])
}

@Test func `a rhythm chosen in the form is settled at once, and none clears it`() throws {
    let desk = try Desk()
    try desk.acmeFollowsSeeded("25/5")
    let fifty = try desk.seededPreset("50/10")
    let block = try desk.add(desk.acme, monday(11), 60)
    var draft = try #require(PlannedBlockDraft(block))

    draft.rhythm = .preset(fifty)
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    #expect(block.focusPreset === fifty)
    #expect(rhythmCopy(of: block) == [50, 10, 0, 0])

    draft.rhythm = BlockRhythm.none
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    #expect(block.focusPreset == nil)
    #expect(rhythmCopy(of: block) == [0, 0, 0, 0])

    draft.rhythm = .workspaceDefault
    draft.workspace = desk.globex
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    #expect(block.focusPreset == nil)
}

@Test func `a change the plan refuses leaves the block, its project and its rhythm as they were`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, on: mondayMeetings, now: morning,
    )
    try desk.add(desk.globex, monday(12, 30), 60)
    var draft = try #require(PlannedBlockDraft(block))
    draft.project = issueDesk.mobileApp
    draft.rhythm = BlockRhythm.none

    draft.start = monday(10, 30)
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    }
    draft.start = monday(12)
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12, 30), monday(13, 30))))) {
        try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    }
    draft.start = monday(11)
    draft.project = issueDesk.reading
    #expect(throws: ProjectAssignmentError.otherWorkspace) {
        try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    }

    #expect(try storedLines(desk) == ["Acme 11:00+60", "Globex 12:30+60"])
    #expect(block.project === issueDesk.webShop)
}

@Test func `a start that passed may stay while the length changes, but a new start must not lie in the past`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    var draft = try #require(PlannedBlockDraft(block))

    draft.minutes = 90
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: monday(11, 30))
    draft.start = monday(11, 15)
    #expect(throws: DayPlanError.startInPast) {
        try desk.planner.change(block, to: draft, on: mondayMeetings, now: monday(11, 30))
    }

    #expect(try storedLines(desk) == ["Acme 11:00+90"])
}

@Test func `a block that was started is no longer planned, and the form changes nothing`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let draft = try #require(PlannedBlockDraft(block))
    try desk.engine.start(planned: block, at: monday(11))

    #expect(throws: DayPlanError.notPlanned) {
        try desk.planner.change(block, to: draft, on: mondayMeetings, now: monday(11, 5))
    }
    #expect(block.state == .running)
}

// MARK: - The working hours

@Test func `the working hours are valid from midnight on, at least a quarter hour long, by the next midnight`() {
    #expect(WorkingHours.standard.isValid)
    #expect(WorkingHours(start: 0, end: 24 * 60).isValid)
    #expect(WorkingHours(start: 23 * 60 + 45, end: 24 * 60).isValid)
    #expect(!WorkingHours(start: 9 * 60, end: 9 * 60).isValid)
    #expect(!WorkingHours(start: 17 * 60, end: 9 * 60).isValid)
    #expect(!WorkingHours(start: -15, end: 9 * 60).isValid)
    #expect(!WorkingHours(start: 9 * 60, end: 24 * 60 + 15).isValid)
    // Shorter than ``DayPlanner/step`` leaves the setting's steppers no room.
    #expect(!WorkingHours(start: 0, end: 10).isValid)
    #expect(!WorkingHours(start: 1430, end: 1440).isValid)
    #expect(WorkingHours(start: 1425, end: 1440).isValid)
    #expect(WorkingHours(start: 0, end: 15).isValid)
}

@Test func `time off over the whole working day is off all day, in the day off and on Today's timeline alike`() throws {
    let desk = try Desk()
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects)
    let mornings = WorkingHours(start: 9 * 60, end: 13 * 60)
    func timeline(_ hours: WorkingHours) throws -> DayTimeline {
        try DayTimeline(
            day: halfPastTen, entries: [], meetings: desk.day([globexMorning], on: halfPastTen),
            choices: desk.calendars, in: desk.context, now: halfPastTen, calendar: prague, workingHours: hours,
        )
    }
    func off(_ hours: WorkingHours) throws -> WorkspaceOff? {
        try DayOff(
            desk.day([globexMorning], on: halfPastTen), in: desk.context, now: halfPastTen, calendar: prague,
            workingHours: hours,
        ).off(desk.globex.id)
    }

    #expect(try off(nineToFive) == .until(monday(13)))
    #expect(try timeline(nineToFive).offHours.map(\.start) == [monday(9)])
    #expect(try off(mornings) == .allDay)
    #expect(try timeline(mornings).offHours.isEmpty)
}
