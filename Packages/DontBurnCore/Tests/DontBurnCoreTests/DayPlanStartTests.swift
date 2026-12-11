@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: starting a planned block through the timer engine. The block
// itself becomes the running one, from the real start, and exactly one entry
// runs. A block that is no longer planned, here or in another context on
// this store, is refused before anything changes. Two devices that both start
// a block before they sync are left to the sync work of phase 6.

/// `block` as another context on the same store finds it.
private func found(_ block: TimeBlock, in context: ModelContext) throws -> TimeBlock {
    let id = block.id
    return try #require(try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.id == id })).first)
}

@Test func `starting a planned block makes that same block run from the real start, its minutes kept`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, project: issueDesk.webShop, issue: issue412,
        on: mondayMeetings, now: morning,
    )
    // He sat in the Acme weekly until 11:00, so 11:07 is no pause of more than 30 minutes.
    try insert(desk.context, desk.acme, monday(10), monday(11), kind: .meeting, source: .calendar)

    try desk.engine.start(planned: block, at: monday(11, 7))

    #expect(try desk.engine.runningBlock() === block)
    #expect(blockLine(block) == "Acme 11:07+60")
    #expect(try blocks(desk.context).count == 1)
    #expect(try desk.engine.settle(at: monday(11, 30)) == TimerStatus(
        state: .working, plannedEnd: monday(12, 7), blockTimeLeft: mins(37), breakTimeLeft: nil,
    ))
    let entry = try #require(try entries(desk.context).last)
    #expect(entry.kind == .work)
    #expect(entry.start == monday(11, 7))
    #expect(entry.end == nil)
    #expect(entry.block === block)
    #expect(entry.project === issueDesk.webShop)
    #expect(entry.issueLink?.key == "ACM-412")
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a planned block started early or missed keeps its minutes, late after a pause ends at its plan`() throws {
    // No work before any of them: early at 10:40, late at 11:30, and at 14:10, after its planned end.
    for (start, minutes) in [(monday(10, 40), 60.0), (monday(11, 30), 30), (monday(14, 10), 60)] {
        let desk = try Desk()
        let block = try desk.add(desk.acme, monday(11), 60)

        try desk.engine.start(planned: block, at: start)

        let plan = try desk.dayPlan(at: start)
        #expect(plan.running == DateInterval(start: start, duration: mins(minutes)))
        #expect(plan.blocks.isEmpty)
        #expect(plan.missed.isEmpty)
        #expect(try desk.engine.settle(at: start + mins(minutes)) == .idle)
        #expect(try entries(desk.context).map(\.end) == [start + mins(minutes)])
    }
}

@Test func `whatever runs ends at the instant a planned block starts, and exactly one entry runs`() throws {
    let desk = try Desk()
    let planned = try desk.add(desk.acme, monday(12), 60)
    try desk.engine.start(desk.globex, minutes: 120, at: monday(11))
    try desk.engine.startBreak(minutes: 15, at: monday(11, 30))

    try desk.engine.start(planned: planned, at: monday(11, 40))

    let all = try entries(desk.context)
    #expect(all.map(\.kind) == [.work, .break, .work])
    #expect(all.map(\.end) == [monday(11, 30), monday(11, 40), nil])
    #expect(all.map(\.workspace?.name) == ["Globex", "Globex", "Acme"])
    #expect(try blocks(desk.context).map(\.state) == [.done, .running])
    #expect(try desk.engine.runningBlock() === planned)
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a planned block already started, finished or removed is refused before anything changes`() throws {
    let desk = try Desk()
    let first = try desk.add(desk.acme, monday(11), 60)
    let removed = try desk.add(desk.globex, monday(15), 45)
    try desk.engine.start(planned: first, at: monday(11))
    try desk.planner.remove(removed)

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: first, at: monday(11, 30)) }
    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: removed, at: monday(11, 30)) }
    #expect(try desk.engine.runningBlock() === first)
    #expect(try entries(desk.context).map(\.end) == [nil])
    #expect(blockLine(first) == "Acme 11:00+60")

    try desk.engine.end(at: monday(11, 40))
    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: first, at: monday(11, 50)) }
    #expect(try desk.engine.settle(at: monday(11, 50)) == .idle)
    #expect(try blocks(desk.context).map(\.state) == [.done])
}

@Test func `a planned block started in another context on this store is refused here`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let (other, otherContext) = desk.restarted()

    try other.start(planned: found(block, in: otherContext), at: monday(11, 2))

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: block, at: monday(11, 3)) }
    let fresh = desk.restarted().context
    #expect(try blocks(fresh).map(\.state) == [.running])
    #expect(try entries(fresh).map(\.start) == [monday(11, 2)])
    #expect(try entries(fresh).map(\.end) == [nil])
}

@Test func `a planned block removed in another context on this store cannot be started here`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let otherContext = desk.restarted().context

    try DayPlanner(context: otherContext).remove(found(block, in: otherContext))

    #expect(throws: DayPlanError.notPlanned) { try desk.engine.start(planned: block, at: monday(11)) }
    #expect(try desk.engine.settle(at: monday(11)) == .idle)
    #expect(try entries(desk.context).isEmpty)
}

@Test func `a started block copies its preset as it is now, or keeps its copy when the preset is gone`() throws {
    let desk = try Desk()
    let preset = try desk.acmeFollowsSeeded("25/5")
    let kept = try desk.add(desk.acme, monday(11), 60)
    let orphan = try desk.add(desk.acme, monday(15), 60)
    preset.focusMinutes = 30
    try desk.context.save()

    try desk.engine.start(planned: kept, at: monday(11))
    #expect(rhythmCopy(of: kept) == [30, 5, 15, 4])

    desk.context.delete(preset)
    try desk.context.save()
    try desk.engine.start(planned: orphan, at: monday(15))

    #expect(orphan.focusPreset == nil)
    #expect(rhythmCopy(of: orphan) == [25, 5, 15, 4])
    #expect(try desk.engine.rhythm(at: monday(15, 10))?.current.kind == .focus)
}

@Test func `a stored planned block of zero minutes is refused before anything changes`() throws {
    let desk = try Desk()
    let empty = try desk.stored(desk.acme, monday(11), 0)
    try desk.engine.start(desk.globex, at: monday(10, 50))

    #expect(throws: TimerEngineError.invalidMinutes) { try desk.engine.start(planned: empty, at: monday(11)) }

    #expect(empty.state == .planned)
    #expect(try desk.engine.runningWorkspace() === desk.globex)
    #expect(try entries(desk.context).map(\.end) == [nil])
}
