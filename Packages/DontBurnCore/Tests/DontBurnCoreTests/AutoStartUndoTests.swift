@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #187: Undo of a block the plan started by itself, see
// ``AutoStartFixture``. Acme is planned from 11:00 to 13:00 unless a test
// says otherwise. Undo puts back every field the start changed, deletes every
// entry of the block, and works for 5 minutes while the block still runs.

/// Acme planned from 11:00 for 120 minutes on a new desk.
private func plannedAcme() throws -> (Desk, TimeBlock) {
    let desk = try Desk()
    return try (desk, desk.add(desk.acme, monday(11), 120))
}

/// Checks that `block` is planned again as it was, 11:00 for 120 minutes
/// unless said, with no entry and no kept plan, and due again at `now`.
private func expectPlannedAgain(
    _ block: TimeBlock, in desk: Desk, at now: Date, line: String = "Acme 11:00+120",
    sourceLocation: SourceLocation = #_sourceLocation,
) throws {
    #expect(block.state == .planned, sourceLocation: sourceLocation)
    #expect(blockLine(block) == line, sourceLocation: sourceLocation)
    #expect(block.keptPlannedStart == nil, sourceLocation: sourceLocation)
    #expect(block.keptPlannedMinutes == nil, sourceLocation: sourceLocation)
    #expect(block.entries?.isEmpty ?? true, "an entry of the block is left", sourceLocation: sourceLocation)
    #expect(try desk.engine.settle(at: now) == .idle, sourceLocation: sourceLocation)
    #expect(try autoPlan(desk, at: now).offered === block, sourceLocation: sourceLocation)
}

@Test func `an Undo of a block started on time gives back 11:00 and 120 minutes, planned, with no entry`() throws {
    let (desk, acme) = try plannedAcme()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    #expect(blockLine(acme) == "Acme 11:00+120")

    try desk.engine.undo(undo, at: monday(11, 3))

    try expectPlannedAgain(acme, in: desk, at: monday(11, 3))
    #expect(try entries(desk.context).isEmpty)
    // Never started again by itself: skipped, the rule leaves it.
    #expect(try decided(autoRule(.atTheirTime, skipped: [undo.block]), desk, at: monday(11, 3)) == "none")
}

@Test
func `an Undo of a block started at a return after a long pause gives back its planned start and length`() throws {
    let (desk, acme) = try plannedAcme()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11, 40))
    #expect(blockLine(acme) == "Acme 11:40+80")
    #expect(undo.plannedEnd == monday(13))

    try desk.engine.undo(undo, at: monday(11, 41))

    try expectPlannedAgain(acme, in: desk, at: monday(11, 41))
}

@Test func `an Undo of a block started at full length after the block before ran over gives back its plan`() throws {
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(11), 120)
    // Acme ran over into Globex's time, to 11:15, and ran out.
    try desk.engine.start(desk.acme, minutes: 75, at: monday(10))
    #expect(try desk.engine.settle(at: monday(11, 15)) == .idle)
    let undo = try desk.engine.start(planned: globex, byPlanAt: monday(11, 15))
    #expect(blockLine(globex) == "Globex 11:15+120")

    try desk.engine.undo(undo, at: monday(11, 16))

    try expectPlannedAgain(globex, in: desk, at: monday(11, 16), line: "Globex 11:00+120")
    // Acme's own entry stays.
    #expect(try entries(desk.context).map(\.workspace?.name) == ["Acme"])
}

@Test func `an Undo works while the started block is paused or on a break, and deletes its break entries too`() throws {
    let (desk, acme) = try plannedAcme()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    try desk.engine.pause(at: monday(11, 1))
    try desk.engine.undo(undo, at: monday(11, 2))
    try expectPlannedAgain(acme, in: desk, at: monday(11, 2))

    let (onBreak, block) = try plannedAcme()
    let started = try onBreak.engine.start(planned: block, byPlanAt: monday(11))
    try onBreak.engine.startBreak(minutes: 15, at: monday(11, 1))
    #expect(blockEntryLines(block) == ["work 11:00–11:01", "break 11:01–…"])
    try onBreak.engine.undo(started, at: monday(11, 4))
    try expectPlannedAgain(block, in: onBreak, at: monday(11, 4))
    #expect(try entries(onBreak.context).isEmpty)
}

@Test func `an Undo after a switch or an end changes nothing and says the block no longer runs`() throws {
    let (desk, acme) = try plannedAcme()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    try desk.engine.switchTo(desk.globex, at: monday(11, 2))

    #expect(throws: PlanStartUndoError.notRunning) { try desk.engine.undo(undo, at: monday(11, 3)) }
    #expect(acme.state == .done)
    #expect(blockEntryLines(acme) == ["work 11:00–11:02"])
    #expect(try desk.engine.runningBlock()?.workspace === desk.globex)

    let (ended, block) = try plannedAcme()
    let started = try ended.engine.start(planned: block, byPlanAt: monday(11))
    try ended.engine.end(at: monday(11, 2))
    #expect(throws: PlanStartUndoError.notRunning) { try ended.engine.undo(started, at: monday(11, 3)) }
    #expect(block.state == .done)
    #expect(blockEntryLines(block) == ["work 11:00–11:02"])
}

@Test func `an Undo lasts 5 minutes from the start and no longer`() throws {
    let (desk, acme) = try plannedAcme()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    #expect(undo.isOpen(at: monday(11, 5) - 1))
    #expect(!undo.isOpen(at: monday(11, 5)))

    #expect(throws: PlanStartUndoError.expired) { try desk.engine.undo(undo, at: monday(11, 5)) }
    #expect(acme.state == .running)
    #expect(blockLine(acme) == "Acme 11:00+120")
    #expect(blockEntryLines(acme) == ["work 11:00–…"])

    let (early, block) = try plannedAcme()
    let started = try early.engine.start(planned: block, byPlanAt: monday(11))
    try early.engine.undo(started, at: monday(11, 5) - 1)
    try expectPlannedAgain(block, in: early, at: monday(11, 5))
}

@Test func `an Undo puts back the copied rhythm and keeps edits to the running block, such as its issue`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try FocusPreset.seedDefaults(into: desk.context)
    let preset = try desk.seededPreset("25/5")
    let acme = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 120, project: issueDesk.webShop, issue: issue412,
        rhythm: .preset(preset), on: mondayMeetings, now: morning,
    )
    // The preset changes after planning: the start copies it as it is then.
    preset.focusMinutes = 40
    try desk.context.save()
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    #expect(acme.focusMinutes == 40)
    try desk.engine.changeIssue(to: issue415, at: monday(11, 1))

    try desk.engine.undo(undo, at: monday(11, 2))

    #expect(acme.focusMinutes == 25)
    #expect(acme.breakMinutes == 5)
    #expect(acme.issueLink?.key == "ACM-415")
    try expectPlannedAgain(acme, in: desk, at: monday(11, 2))
}

@Test func `a start by the plan refuses a block that is no longer planned, before anything changes`() throws {
    let (desk, acme) = try plannedAcme()
    try desk.engine.start(planned: acme, at: monday(11))

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: acme, byPlanAt: monday(11, 1)) }
    #expect(blockEntryLines(acme) == ["work 11:00–…"])
    let lunch = try desk.addBreak(monday(14, 30), 30)
    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: lunch, byPlanAt: monday(14, 30)) }
}

// MARK: - Late time away

@Test func `time away after a start by the plan counts from the block's start at the earliest`() throws {
    let (desk, acme) = try plannedAcme()
    // His last input came at 11:35, five minutes under the threshold, so he was here at 11:40.
    _ = try desk.engine.start(planned: acme, byPlanAt: monday(11, 40))

    let away = try #require(try desk.engine.timeAway(since: monday(11, 35), returnedAt: monday(12), threshold: 600))

    #expect(away.start == monday(11, 40))
    #expect(away.end == monday(12))
    #expect(away.minutes == 20)
}
