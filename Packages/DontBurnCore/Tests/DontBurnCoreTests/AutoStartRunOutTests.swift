@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #187: a planned item that starts as what runs runs out, see
// ``AutoStartFixture``: blocks that touch, a block extended into the next
// one, what is never interrupted, planned breaks and the run-outs themselves.

@Test(arguments: startingSettings)
func `blocks that touch: the next starts right as the one before runs out, and their entries touch`(
    setting: AutoStart.Setting,
) throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    let globex = try desk.add(desk.globex, monday(12), 45)
    _ = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    let before = try desk.engine.settle(at: monday(11, 59))
    let late = monday(12) + 20
    let after = try desk.engine.settle(at: late)

    let end = try #require(AutoStart.runOut(from: before, at: monday(11, 59), to: after, at: late))
    #expect(end == monday(12))
    #expect(try decided(autoRule(setting, lastRun: ranOut(end)), desk, at: late)
        == "start Globex 12:00+45 at 12:00 after run-out")

    _ = try desk.engine.start(planned: globex, byPlanAt: end)
    #expect(blockLine(globex) == "Globex 12:00+45")
    #expect(blockEntryLines(acme) == ["work 11:00–12:00"])
    #expect(blockEntryLines(globex) == ["work 12:00–…"])
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: startingSettings)
func `a block extended with +15 into the next is not interrupted, and the next starts at its run-out at full length`(
    setting: AutoStart.Setting,
) throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    let globex = try desk.add(desk.globex, monday(12), 60)
    _ = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    try desk.engine.extend(by: 15, at: monday(11, 50))

    #expect(try decided(autoRule(setting, timer: .working), desk, at: monday(12, 5)) == "none")
    let before = try desk.engine.settle(at: monday(12, 14))
    let late = monday(12, 15) + 30
    let after = try desk.engine.settle(at: late)
    let end = try #require(AutoStart.runOut(from: before, at: monday(12, 14), to: after, at: late))
    #expect(end == monday(12, 15))
    #expect(try decided(autoRule(setting, lastRun: ranOut(end)), desk, at: late)
        == "start Globex 12:00+60 at 12:15 after run-out")

    // No pause came before it, so card #184 keeps its full length, and it ends later.
    let undo = try desk.engine.start(planned: globex, byPlanAt: end)
    #expect(blockLine(globex) == "Globex 12:15+60")
    #expect(undo.end == monday(13, 15))
    #expect(undo.plannedEnd == monday(13))
}

@Test(arguments: startingSettings, [TimerState.working, .paused, .onBreak, .idleBreak])
func `a running, paused or breaking block, or a break with nothing running, is never interrupted`(
    setting: AutoStart.Setting, timer: TimerState,
) throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12), 45)
    let rule = autoRule(setting, timer: timer, lastRun: ranOut(monday(12)))

    #expect(try decided(rule, desk, at: monday(12)) == "none")
    #expect(try decided(rule, desk, at: monday(12, 30)) == "none")
}

@Test
func `at their time a planned break starts even while he is away, and the block after it as it runs out`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.add(desk.acme, monday(13), 60)

    #expect(try decided(autoRule(.atTheirTime, presence: .away), desk, at: monday(12))
        == "start Lunch 12:00+60 at 12:00")
    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12))
    #expect(started.end == monday(13))
    #expect(try decided(autoRule(.atTheirTime, timer: .idleBreak, presence: .away), desk, at: monday(12, 30)) == "none")

    let late = monday(13) + 10
    let end = try #require(AutoStart.runOut(from: onIdleBreak(left: 60), at: monday(12, 59), to: .idle, at: late))
    #expect(end == monday(13))
    #expect(try decided(autoRule(.atTheirTime, lastRun: ranOut(end)), desk, at: late)
        == "start Acme 13:00+60 at 13:00 after run-out")
    // Still away as the break runs out: the block waits for him.
    #expect(try decided(autoRule(.atTheirTime, lastRun: ranOut(end), presence: .away), desk, at: late)
        == "wait Acme 13:00+60")
}

@Test func `when the block before ends, a block, a lunch break and the next block chain`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    let lunch = try desk.addBreak(monday(12), 60)
    let globex = try desk.add(desk.globex, monday(13), 45)
    _ = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    #expect(try desk.engine.settle(at: monday(12) + 5) == .idle)

    // A break starts while he is away.
    let away = autoRule(.whenBlockEnds, lastRun: ranOut(monday(12)), presence: .away)
    #expect(try decided(away, desk, at: monday(12) + 5)
        == "start Lunch 12:00+60 at 12:00 after run-out")
    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12))
    #expect(try decided(autoRule(.whenBlockEnds, lastRun: ranOut(monday(13))), desk, at: monday(13) + 5)
        == "start Globex 13:00+45 at 13:00 after run-out")
    _ = try desk.engine.start(planned: globex, byPlanAt: monday(13))
    #expect(blockLine(globex) == "Globex 13:00+45")
    #expect(blockEntryLines(acme) == ["work 11:00–12:00"])
    #expect(blockEntryLines(globex) == ["work 13:00–…"])
}

// MARK: - Run-outs

@Test
func `a run-out is the end of a block or a break with nothing running that ran out by itself, never an end by hand`() {
    let then = monday(11, 59)
    let now = monday(12) + 30
    let paused = TimerStatus(state: .paused, plannedEnd: monday(12), blockTimeLeft: nil, breakTimeLeft: nil)
    let onBreak = TimerStatus(state: .onBreak, plannedEnd: monday(12), blockTimeLeft: nil, breakTimeLeft: 30)

    #expect(AutoStart.runOut(from: working(until: monday(12)), at: then, to: .idle, at: now) == monday(12))
    #expect(AutoStart.runOut(from: onBreak, at: then, to: .idle, at: now) == monday(12))
    #expect(AutoStart.runOut(from: onIdleBreak(left: 45), at: then, to: .idle, at: now) == monday(11, 59) + 45)
    // Still running, or the next one runs already.
    let next = working(until: monday(13))
    #expect(AutoStart.runOut(from: working(until: monday(12)), at: then, to: next, at: now) == nil)
    // Its end still lay ahead, so it was ended by hand.
    #expect(AutoStart.runOut(from: working(until: monday(12, 30)), at: then, to: .idle, at: now) == nil)
    // A paused block never runs out, and nothing ran.
    #expect(AutoStart.runOut(from: paused, at: then, to: .idle, at: now) == nil)
    #expect(AutoStart.runOut(from: .idle, at: then, to: .idle, at: now) == nil)
    #expect(AutoStart.runOut(from: onIdleBreak(left: 600), at: then, to: .idle, at: now) == nil)
}
