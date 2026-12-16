@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #218: a planned item may end exactly when the next thing starts, and
// start exactly when the thing before it ends, read in the whole minutes
// Today shows and sets. A neighbour a few seconds into its minute, as the
// running block, a calendar's time or a start kept by a drag leaves it, only
// touches. A minute more overlaps and stays refused. Monday 7 December 2026
// in Prague, planned at 8:00 unless said. A test that takes `withCalendar`
// runs once with no calendar and once with a meeting out of the way.

/// Monday at `hour`:`minute` and `second` seconds on Prague's clock.
private func monday(_ hour: Int, _ minute: Int, second: Int) -> Date {
    local(12, 7, hour, minute, second: second)
}

/// Monday with no calendar: no meeting and no calendar chosen.
private let noCalendar = meetingDay([], choices: CalendarChoices([]))

/// Monday with Globex sync from 16:00 to 16:30, out of every test's way.
private let farMeeting = meetingDay([calendarEvent("Globex sync", monday(16), monday(16, 30), in: globexProjects)])

/// Monday with Acme review from `start` to `end`.
private func meeting(_ start: Date, _ end: Date) -> MeetingDay {
    meetingDay([calendarEvent("Acme review", start, end)])
}

/// Today's plan of `day` in `desk`, read at `now`, with the working day from 9:00 to 17:00.
private func planning(_ desk: Desk, _ day: MeetingDay, at now: Date) throws -> PlanningDay {
    try PlanningDay(day, workingHours: nineToFive, in: desk.context, now: now)
}

/// The draft of a block of `workspace` from `start` for `minutes`, as the form holds it.
private func draft(_ workspace: Workspace, _ start: Date, _ minutes: Int) -> PlanDraft {
    PlanDraft(
        isBreak: false, start: start, minutes: minutes, workspace: workspace, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: "",
    )
}

/// Adds a block of `workspace` from `start` for `minutes` on `day` at `now`
/// as the form's Add does: an insert, which cuts the planned blocks in its way.
@MainActor
@discardableResult
private func formAdd(
    _ desk: Desk, _ workspace: Workspace, _ start: Date, _ minutes: Int, on day: MeetingDay, now: Date = morning,
) throws -> PlanInsertion {
    try PlanChoice().add(
        draft(workspace, start, minutes), on: planning(desk, day, at: now), planner: desk.planner, now: now,
    )
}

/// Moves `block` by `minutes` on `day` at `now`, as a drag on the timeline or an arrow key does.
@MainActor
private func drag(_ desk: Desk, _ block: TimeBlock, by minutes: Int, on day: MeetingDay, now: Date = morning) throws {
    try PlanChoice().move(.block(block), by: minutes, on: planning(desk, day, at: now), planner: desk.planner, now: now)
}

// MARK: - The neighbour before the item

@MainActor
@Test func `a block may start in the minute a meeting ends a few seconds into, by add and by the form`() throws {
    let day = meeting(monday(12, 0, second: 30), monday(13, 0, second: 30))

    let addDesk = try Desk()
    #expect(throws: Never.self) { try addDesk.add(addDesk.acme, monday(13), 60, on: day) }
    let formDesk = try Desk()
    #expect(throws: Never.self) { try formAdd(formDesk, formDesk.acme, monday(13), 60, on: day) }
}

@Test(arguments: [false, true])
func `a block or a break may start in the minute the running block ends a few seconds into`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let now = monday(10, 30)
    let blockDesk = try Desk()
    // Started by hand at the real moment, so it ends at 11:00:23, shown as 11:00.
    try blockDesk.engine.start(blockDesk.globex, minutes: 60, at: monday(10, 0, second: 23))
    #expect(try blockDesk.dayPlan(day, at: now).running?.end == monday(11, 0, second: 23))
    #expect(throws: Never.self) { try blockDesk.add(blockDesk.acme, monday(11), 60, on: day, now: now) }

    let breakDesk = try Desk()
    try breakDesk.engine.start(breakDesk.globex, minutes: 60, at: monday(10, 0, second: 23))
    let walk = try breakDesk.addBreak(monday(15), 30, "Walk", on: day, now: now)
    #expect(throws: Never.self) { try breakDesk.planner.move(walk, to: monday(11), on: day, now: now) }
}

@MainActor
@Test(arguments: [false, true])
func `a block may start in the minute a block started late ends, rounded up to a whole minute`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let planned = try desk.add(desk.globex, monday(10), 60, on: day)
    // Card #184: started late after a long pause, it runs until its planned end, rounded up.
    try desk.engine.start(planned: planned, at: monday(10, 40, second: 30))
    #expect(try desk.dayPlan(day, at: monday(10, 45)).running?.end == monday(11, 0, second: 30))

    #expect(throws: Never.self) { try formAdd(desk, desk.acme, monday(11), 60, on: day, now: monday(10, 45)) }
}

@Test(arguments: [false, true])
func `a block may start in the minute a planned break ends a few seconds into`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    try desk.addBreak(monday(10, 0, second: 23), 60, on: day)

    #expect(throws: Never.self) { try desk.add(desk.acme, monday(11), 60, on: day) }
}

@MainActor
@Test(arguments: [false, true])
func `a block may be dragged to the minute a planned block ends a few seconds into`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let acme = try desk.add(desk.acme, monday(11, 15), 60, on: day)

    #expect(throws: Never.self) { try drag(desk, acme, by: -15, on: day) }
    #expect(blockLine(acme) == "Acme 11:00+60")
}

@MainActor
@Test(arguments: [false, true])
func `a click right after a planned block that ends a few seconds into the minute leaves that block alone`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let today = try planning(desk, day, at: morning)
    let opening = try #require(today.openings.first { $0.interval.contains(monday(11, 5)) })
    let choice = PlanChoice()
    let item = choice.click(at: monday(11, 5), in: opening)
    let added = today.draft(for: item)
    #expect(added.start == monday(11))

    // The form names no cut before Add, and Add cuts nothing, so there is nothing to undo.
    #expect(today.cuts(of: added).isEmpty)
    let insertion = try choice.add(added, on: today, planner: desk.planner, now: morning)
    #expect(!insertion.changesBlocks)
    #expect(globex.plannedStart == monday(10, 0, second: 23))
    #expect(globex.plannedMinutes == 60)
}

// MARK: - The neighbour after the item

@MainActor
@Test func `a block whose start has seconds may end in the minute a meeting starts, by every change`() throws {
    let day = meeting(monday(12), monday(13))
    let start = monday(11, 0, second: 23)

    let addDesk = try Desk()
    #expect(throws: Never.self) { try addDesk.add(addDesk.acme, start, 60, on: day) }
    let formDesk = try Desk()
    #expect(throws: Never.self) { try formAdd(formDesk, formDesk.acme, start, 60, on: day) }

    let lengthDesk = try Desk()
    let dragged = try lengthDesk.add(lengthDesk.acme, start, 45, on: day)
    // A drag of its end, or the key that makes it longer.
    #expect(throws: Never.self) {
        try PlanChoice().changeLength(
            of: .block(dragged), by: 15, on: planning(lengthDesk, day, at: morning),
            planner: lengthDesk.planner, now: morning,
        )
    }

    let changeDesk = try Desk()
    let changed = try changeDesk.add(changeDesk.acme, start, 45, on: day)
    var form = try #require(PlannedBlockDraft(changed))
    form.minutes = 60
    #expect(throws: Never.self) { try changeDesk.planner.change(changed, to: form, on: day, now: morning) }
}

@MainActor
@Test(arguments: [false, true])
func `a block whose start has seconds may be dragged to end in the minute a planned block starts`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(12), 60, on: day)
    let acme = try desk.add(desk.acme, monday(10, 45, second: 23), 60, on: day)

    #expect(throws: Never.self) { try drag(desk, acme, by: 15, on: day) }
    #expect(acme.plannedStart == monday(11, 0, second: 23))

    // The form's Add of such a block leaves the block after it alone too.
    try desk.planner.remove(acme)
    let insertion = try formAdd(desk, desk.acme, monday(11, 0, second: 23), 60, on: day)
    #expect(!insertion.changesBlocks)
    #expect(globex.plannedStart == monday(12))
    #expect(globex.plannedMinutes == 60)
}

@Test(arguments: [false, true])
func `a block or a break whose start has seconds may end in the minute a planned break starts`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let blockDesk = try Desk()
    try blockDesk.addBreak(monday(12), 60, on: day)
    #expect(throws: Never.self) { try blockDesk.add(blockDesk.acme, monday(11, 0, second: 23), 60, on: day) }

    let breakDesk = try Desk()
    try breakDesk.addBreak(monday(12), 60, on: day)
    let walk = try breakDesk.addBreak(monday(11, 0, second: 23), 45, "Walk", on: day)
    var form = PlanDraft(walk)
    form.minutes = 60
    #expect(throws: Never.self) { try breakDesk.planner.change(walk, to: form, on: day, now: morning) }
}

// MARK: - Reading the plan

@Test(arguments: [false, true])
func `a planned block that only touches the running block is not marked in its way`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let after = try desk.add(desk.acme, monday(11), 60, on: day, now: monday(9))
    // Missed at its end, 10:00:30, which lies seven seconds after the running block's start.
    let before = try desk.stored(desk.personal, monday(9, 0, second: 30), 60)
    try desk.engine.start(desk.globex, minutes: 60, at: monday(10, 0, second: 23))

    let plan = try desk.dayPlan(day, at: monday(10, 5))
    #expect(plan.obstacle(for: after) == nil)
    #expect(plan.obstacle(for: before) == nil)
}

// MARK: - A minute more still overlaps

@Test func `a block one minute into a meeting is refused, whatever seconds either has`() throws {
    let desk = try Desk()
    let whole = meeting(monday(12), monday(13))
    let lateMeeting = meeting(monday(12, 0, second: 30), monday(13, 0, second: 30))
    let earlyMeeting = meeting(monday(11, 59, second: 30), monday(13))

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(12), monday(13))))) {
        try desk.add(desk.acme, monday(11, 1), 60, on: whole)
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(12), monday(13))))) {
        try desk.add(desk.acme, monday(11, 1, second: 23), 60, on: whole)
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(12, 0, second: 30), monday(13, 0, second: 30))))) {
        try desk.add(desk.acme, monday(12, 59), 60, on: lateMeeting)
    }
    // It shows as 11:59, a minute before the block ends.
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(11, 59, second: 30), monday(13))))) {
        try desk.add(desk.acme, monday(11), 60, on: earlyMeeting)
    }
    #expect(try blocks(desk.context).isEmpty)
}

@MainActor
@Test(arguments: [false, true])
func `a block one minute into the running block, a planned block or a planned break is refused`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    try desk.engine.start(desk.globex, minutes: 60, at: monday(10, 0, second: 23))
    let running = stretch(monday(10, 0, second: 23), monday(11, 0, second: 23))
    try desk.add(desk.personal, monday(12), 60, on: day, now: monday(10, 30))
    try desk.addBreak(monday(14), 60, on: day, now: monday(10, 30))

    #expect(throws: DayPlanError.inTheWay(.runningBlock(running))) {
        try desk.add(desk.acme, monday(10, 59), 60, on: day, now: monday(10, 30))
    }
    #expect(throws: DayPlanError.inTheWay(.runningBlock(running))) {
        try formAdd(desk, desk.acme, monday(10, 59), 60, on: day, now: monday(10, 30))
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12), monday(13))))) {
        try desk.add(desk.acme, monday(11, 1), 60, on: day, now: monday(10, 30))
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(14), monday(15))))) {
        try desk.add(desk.acme, monday(13, 1), 60, on: day, now: monday(10, 30))
    }
    #expect(try blocks(desk.context).count == 2)
}

@MainActor
@Test func `the form's Add one minute into a planned block still cuts it`() throws {
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(12), 60, on: noCalendar)

    let insertion = try formAdd(desk, desk.acme, monday(11, 1), 60, on: noCalendar)

    #expect(insertion.changesBlocks)
    #expect(blockLine(globex) == "Globex 12:01+59")
}

// MARK: - Lanes on Today's timeline

/// The place of each of `spans`, in the order of their starts, as `lane/lanes`.
private func lanes(_ spans: [(start: Date, end: Date)]) -> [String] {
    DayTimeline.lanes(of: spans).map { "\($0.lane)/\($0.lanes)" }
}

@Test func `a block at the minute the running block ends a few seconds into is drawn in its lane`() {
    #expect(lanes([(monday(8, 0, second: 7), monday(9, 0, second: 7)), (monday(9), monday(10))]) == ["0/1", "0/1"])
}

@Test func `items that touch on whole minutes share a lane`() {
    #expect(lanes([(monday(8), monday(9)), (monday(9), monday(10))]) == ["0/1", "0/1"])
}

@Test func `items that overlap by a minute are drawn side by side, whatever seconds they have`() {
    #expect(lanes([(monday(8), monday(9, 1)), (monday(9), monday(10))]) == ["0/2", "1/2"])
    #expect(lanes([(monday(8, 0, second: 7), monday(9, 1, second: 7)), (monday(9), monday(10))]) == ["0/2", "1/2"])
}

@Test func `a lane is free again at the minute its item ends a few seconds into, so a group takes no extra lane`() {
    let spans = [(monday(8), monday(9, 0, second: 7)), (monday(8, 30), monday(9, 30)), (monday(9), monday(10))]

    #expect(lanes(spans) == ["0/2", "1/2", "0/2"])
    #expect(lanes([]).isEmpty)
}
