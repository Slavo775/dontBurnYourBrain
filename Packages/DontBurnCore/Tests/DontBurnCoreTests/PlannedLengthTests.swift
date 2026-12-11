@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #184: a planned block started late after a pause of more than 30
// minutes runs only until its planned end. Every other start keeps its
// planned length from the real start. Acme's block is planned on Monday
// 7 December 2026 from 11:00 for 60 minutes, at 8:00, on the sample
// workspaces of ``Desk``, unless a test says otherwise. Each offer is read
// through ``DuePlan`` at the moment of the start, and the start goes through
// ``TimerEngine/start(planned:at:)``. The kept plan stays 11:00 for 60.

/// Today's plan at `now`, as the panel, its Today and the command bar read it.
private func duePlan(_ desk: Desk, at now: Date) throws -> DuePlan {
    try DuePlan(dayOff(desk, at: now), in: desk.context, calendar: prague)
}

/// Plans Acme from 11:00 for 60 minutes on a new desk, lets `before` track
/// what went on first, reads the offer at `start` and starts the block there.
/// Checks that the start gives what was offered, that the countdown ends
/// there, and that the kept plan is 11:00 for 60. Returns the minutes it runs.
private func minutesStarted(
    at start: Date, sourceLocation: SourceLocation = #_sourceLocation, after before: (Desk) throws -> Void = { _ in },
) throws -> Int {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try before(desk)
    let offer = try duePlan(desk, at: start).length(of: block)
    #expect(blockLine(block) == "Acme 11:00+60", "reading the offer changed the plan", sourceLocation: sourceLocation)

    try desk.engine.start(planned: block, at: start)

    #expect(block.keptPlan == stretch(monday(11), monday(12)), sourceLocation: sourceLocation)
    #expect(block.plannedStart == start, sourceLocation: sourceLocation)
    #expect(block.plannedMinutes == offer.minutes, "the start gave another length", sourceLocation: sourceLocation)
    #expect(offer.end == start + mins(Double(offer.minutes)), sourceLocation: sourceLocation)
    #expect(try desk.engine.settle(at: start).plannedEnd == offer.end, sourceLocation: sourceLocation)
    #expect(try desk.engine.settle(at: offer.end) == .idle, sourceLocation: sourceLocation)
    return block.plannedMinutes
}

/// A Globex work entry from `start` to `end`, of the timer unless said.
private func globexWork(_ start: Date, _ end: Date, source: TimeEntrySource = .timer) -> (Desk) throws -> Void {
    { desk in try insert(desk.context, desk.globex, start, end, source: source) }
}

// MARK: - The start and its offer

@Test func `a block started on time keeps its planned length`() throws {
    #expect(try minutesStarted(at: monday(11)) == 60)
}

@Test func `a block started 30 minutes late with nothing worked that day ends at its planned end`() throws {
    #expect(try minutesStarted(at: monday(11, 30)) == 30)
}

@Test func `a block started 30 minutes late after work that ended 10 minutes before keeps its planned length`() throws {
    #expect(try minutesStarted(at: monday(11, 30), after: globexWork(monday(10, 30), monday(11, 20))) == 60)
    #expect(try minutesStarted(
        at: monday(11, 30), after: globexWork(monday(10, 30), monday(11, 20), source: .manual),
    ) == 60)
}

@Test func `a pause of exactly 30 minutes keeps the planned length, and one of 31 ends at the planned end`() throws {
    #expect(try minutesStarted(at: monday(11, 30), after: globexWork(monday(10), monday(11))) == 60)
    #expect(try minutesStarted(at: monday(11, 30), after: globexWork(monday(10), monday(10, 59))) == 30)
}

@Test func `a break entry, a break with nothing running and a paused block all count as pause`() throws {
    // A break inside a running Globex block from 10:45, still running at the start, 45 minutes in.
    #expect(try minutesStarted(at: monday(11, 30)) { desk in
        try desk.engine.start(desk.globex, minutes: 180, at: monday(9, 30))
        try desk.engine.startBreak(minutes: 60, at: monday(10, 45))
    } == 30)
    // Globex ended at 10:45, then a break with no block, still running at the start.
    var idleBreak: IdleBreak?
    let afterIdleBreak = try minutesStarted(at: monday(11, 30)) { desk in
        try desk.engine.start(desk.globex, minutes: 180, at: monday(9, 30))
        try desk.engine.end(at: monday(10, 45))
        try QuickAction.startBreak(minutes: 60, with: desk.engine, idleBreak: &idleBreak, at: monday(10, 45))
    }
    #expect(idleBreak?.end == monday(11, 45))
    #expect(afterIdleBreak == 30)
    // Globex paused at 10:45 and never resumed.
    #expect(try minutesStarted(at: monday(11, 30)) { desk in
        try desk.engine.start(desk.globex, minutes: 180, at: monday(9, 30))
        try desk.engine.pause(at: monday(10, 45))
    } == 30)
}

@Test func `a meeting entry counts as work, from the calendar or added by hand`() throws {
    for source in [TimeEntrySource.calendar, .manual] {
        #expect(try minutesStarted(at: monday(11, 30)) { desk in
            try insert(desk.context, desk.acme, monday(10, 30), monday(11, 20), kind: .meeting, source: source)
        } == 60)
    }
}

@Test func `a switch from a running block keeps the planned length, as its entry is still open`() throws {
    #expect(try minutesStarted(at: monday(11, 30)) { desk in
        try desk.engine.start(desk.globex, minutes: 180, at: monday(9, 30))
    } == 60)
}

@Test func `an entry that runs across the start counts as work, and a meeting later today does not`() throws {
    // Added by hand over the start, so the pause has not begun.
    #expect(try minutesStarted(at: monday(11, 30), after: globexWork(monday(11, 20), monday(11, 45), source: .manual))
        == 60)
    // A meeting later today has not happened yet, so nothing was worked before the start.
    #expect(try minutesStarted(at: monday(11, 30)) { desk in
        try insert(desk.context, desk.acme, monday(13), monday(14), kind: .meeting, source: .manual)
    } == 30)
}

@Test func `a late start rounds up to a whole minute, so within the first minute it keeps its planned length`() throws {
    let lateBy30 = local(12, 7, 11, 30, second: 20)
    #expect(try minutesStarted(at: lateBy30) == 30)
    // 29:40 to the planned end, rounded up, so it ends 20 seconds after it.
    #expect(try duePlan(Desk(), at: lateBy30).length(plannedFrom: monday(11), minutes: 60).end
        == local(12, 7, 12, 0, second: 20))
    let lateBy1 = local(12, 7, 11, 0, second: 30)
    #expect(try minutesStarted(at: lateBy1) == 60)
    #expect(try !duePlan(Desk(), at: lateBy1).length(plannedFrom: monday(11), minutes: 60).isShortened)
}

@Test func `an early start keeps its planned length from the real start`() throws {
    #expect(try minutesStarted(at: monday(10, 40)) == 60)
}

@Test func `a missed block keeps its planned length, started at its planned end or after it`() throws {
    #expect(try minutesStarted(at: monday(12)) == 60)
    #expect(try minutesStarted(at: monday(12, 10)) == 60)
}

@Test func `when the clock moved back, the block starts after the latest entry and the pause counts to there`() throws {
    // Globex worked until 11:40, then the clock went back to 11:35: it starts at 11:40, straight after work.
    let afterWork = try Desk()
    let block = try afterWork.add(afterWork.acme, monday(11), 60)
    try afterWork.engine.start(afterWork.globex, minutes: 50, at: monday(10, 50))
    _ = try afterWork.engine.settle(at: monday(11, 45))
    #expect(try duePlan(afterWork, at: monday(11, 35)).length(of: block).minutes == 60)
    try afterWork.engine.start(planned: block, at: monday(11, 35))
    #expect(blockLine(block) == "Acme 11:40+60")
    #expect(block.keptPlan == stretch(monday(11), monday(12)))

    // Globex worked until 10:15, then a break to its end at 11:30, then the clock went back to 11:20: it starts at
    // 11:30, after a pause from 10:15, and ends at its planned end. The offer, read at 11:20, ends there too.
    let afterBreak = try Desk()
    let late = try afterBreak.add(afterBreak.acme, monday(11), 60)
    try afterBreak.engine.start(afterBreak.globex, minutes: 120, at: monday(9, 30))
    try afterBreak.engine.startBreak(minutes: 75, at: monday(10, 15))
    _ = try afterBreak.engine.settle(at: monday(11, 45))
    let offer = try duePlan(afterBreak, at: monday(11, 20)).length(of: late)
    #expect(offer.minutes == 40)
    #expect(offer.end == monday(12))
    try afterBreak.engine.start(planned: late, at: monday(11, 20))
    #expect(blockLine(late) == "Acme 11:30+30")
    #expect(late.keptPlan == stretch(monday(11), monday(12)))
    #expect(try afterBreak.engine.settle(at: monday(11, 40)).plannedEnd == monday(12))
    try expectHistoryKeepsRules(afterBreak.context)
}

// MARK: - After the start, History and the parts left out

@Test func `a block that ends at its plan is lengthened by +15, and History compares it with its whole plan`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try desk.engine.start(planned: block, at: monday(11, 30))

    try desk.engine.extend(by: 15, at: monday(11, 50))

    #expect(try desk.engine.settle(at: monday(11, 50)).plannedEnd == monday(12, 15))
    #expect(try desk.engine.settle(at: monday(12, 15)) == .idle)
    #expect(block.keptPlan == stretch(monday(11), monday(12)))
    let log = try DayLog(day: monday(0), in: desk.context, now: tuesday(9), calendar: prague)
    let past = try PastPlan(desk.day(), log: log, workingHours: nineToFive, in: desk.context, now: tuesday(9))
    #expect(past.blocks.map(\.interval) == [stretch(monday(11), monday(12))])
    #expect(comparisonLines(past.comparison) == ["Acme 45/60", "unplanned 0"])
}

@Test func `a planned break started late keeps its full length`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12, 30), 30)

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(12, 45))

    #expect(started.start == monday(12, 45))
    #expect(started.end == monday(13, 15))
}

@Test func `a block started by hand while a planned block is due runs its own length, and the plan waits`() throws {
    let desk = try Desk()
    let planned = try desk.add(desk.acme, monday(11), 60)

    try desk.engine.start(desk.acme, minutes: 60, at: monday(11, 30))

    #expect(try desk.engine.settle(at: monday(11, 30)).plannedEnd == monday(12, 30))
    #expect(try desk.engine.runningBlock() !== planned)
    #expect(planned.isPlanned)
    #expect(blockLine(planned) == "Acme 11:00+60")
    #expect(planned.keptPlan == nil)
}

@Test func `a notification promises no length, and its Start follows the rule when it is pressed`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let plan = try duePlan(desk, at: monday(11, 30))
    // It carries the planned time alone, as its text "Planned 11:00 to 12:00." shows it.
    #expect(plan.announcements.map(\.planned) == [stretch(monday(11), monday(12))])

    let due: TimeBlock? = if case let .start(due) = plan.start(fromAlertOf: block.id) {
        due
    } else {
        nil
    }
    try desk.engine.start(planned: #require(due), at: monday(11, 30))

    #expect(blockLine(block) == "Acme 11:30+30")
    #expect(block.keptPlan == stretch(monday(11), monday(12)))
}

// MARK: - When the offers change

@Test func `the next change is when the pause passes 30 minutes while a block is due, then each lost minute`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try insert(desk.context, desk.globex, monday(10, 30), monday(11, 10))
    let firstLate = local(12, 7, 11, 40, second: 1)

    #expect(try duePlan(desk, at: monday(11, 20)).length(of: block).minutes == 60)
    #expect(try duePlan(desk, at: monday(11, 20)).nextChange(after: monday(11, 20)) == monday(11, 40))
    // Exactly 30 minutes is no long pause yet.
    #expect(try duePlan(desk, at: monday(11, 40)).length(of: block).minutes == 60)
    #expect(try duePlan(desk, at: firstLate).length(of: block).minutes == 20)
    #expect(try duePlan(desk, at: firstLate).nextChange(after: firstLate) == monday(11, 41))
    #expect(try duePlan(desk, at: monday(11, 41)).length(of: block).minutes == 19)
    #expect(try duePlan(desk, at: monday(11, 41)).nextChange(after: monday(11, 41)) == monday(11, 42))
    #expect(blockLine(block) == "Acme 11:00+60")
}

@Test func `while work is still open, the next change names no end of a pause`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 90)
    try desk.engine.start(desk.globex, minutes: 180, at: monday(9, 30))

    let plan = try duePlan(desk, at: monday(11, 30))

    #expect(plan.length(of: block).minutes == 90)
    // Not 12:00, 30 minutes after now: the pause starts only once the work ends.
    #expect(plan.nextChange(after: monday(11, 30)) == monday(12, 30))
}

@Test func `a pause that passes 30 minutes while no block is due changes nothing, and without a plan neither`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.globex, monday(9), monday(9, 30))
    #expect(try duePlan(desk, at: monday(9, 40)).nextChange(after: monday(9, 40)) == nil)

    try desk.add(desk.acme, monday(11), 60)
    // The pause ends at 10:00, before the block is due, so the next change is its start.
    #expect(try duePlan(desk, at: monday(9, 40)).nextChange(after: monday(9, 40)) == monday(11))
    // On time, after the pause, it loses its first minute at 11:01.
    #expect(try duePlan(desk, at: monday(11)).nextChange(after: monday(11)) == monday(11, 1))
}
