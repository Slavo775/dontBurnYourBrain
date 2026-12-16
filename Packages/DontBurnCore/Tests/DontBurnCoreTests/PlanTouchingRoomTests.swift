@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #218: an item the plan accepts beside another, because the two only
// touch in whole minutes, stays as planned when a calendar reading makes
// room for meetings and when an insert is undone. A minute more still makes
// room or refuses. Monday 7 December 2026 in Prague, planned at 8:00, with
// the helpers of ``PlanTouchingTests`` and ``PlanRoomFixture``.

// MARK: - Making room for meetings

// Each calendar reading makes room in the plan. A meeting that only touches
// an item in whole minutes takes nothing from it, so Today shows no "Plan
// adjusted for a meeting".

@MainActor
@Test(arguments: [23, 40])
func `a meeting at the minute a block ends a few seconds into makes no room in it`(second: Int) throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(11, 0, second: second), 60)

    #expect(try desk.makeRoom([roomMeeting("K", monday(12), monday(13))]) == nil)

    #expect(block.plannedStart == monday(11, 0, second: second))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
    #expect(try desk.roomLines() == ["Acme 11:00+60"])
}

@MainActor
@Test func `a meeting that ends a few seconds into the minute a block starts makes no room in it`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(13), 60)

    #expect(try desk.makeRoom([roomMeeting("K", monday(12, 0, second: 30), monday(13, 0, second: 30))]) == nil)

    #expect(block.plannedStart == monday(13))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
    #expect(try desk.roomLines() == ["Acme 13:00+60"])
}

@MainActor
@Test func `a meeting one minute into a block still makes room in it, whatever seconds it has`() throws {
    let atEnd = try Desk()
    try atEnd.plan(atEnd.acme, monday(11), 60)
    let atStart = try Desk()
    try atStart.plan(atStart.acme, monday(13), 60)

    let end = try atEnd.makeRoom([roomMeeting("K", monday(11, 59), monday(13))])
    let start = try atStart.makeRoom([roomMeeting("K", monday(12, 0, second: 30), monday(13, 1, second: 30))])

    #expect(end?.meetings == [stretch(monday(11, 59), monday(13))])
    #expect(try atEnd.roomLines() == ["Acme 11:00+59 of 11:00+60 for K"])
    #expect(start?.meetings == [stretch(monday(12, 0, second: 30), monday(13, 1, second: 30))])
    #expect(try atStart.roomLines() == ["Acme 13:01+59 of 13:00+60 for K"])
}

@MainActor
@Test
func `a meeting a block only touches is not named beside one that cuts it, and takes nothing once alone`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(11, 0, second: 40), 60)
    let cutting = roomMeeting("M1", monday(11, 15), monday(11, 30))
    let touching = roomMeeting("M2", monday(12), monday(13))

    let adjustment = try desk.makeRoom([cutting, touching])

    #expect(adjustment?.meetings == [stretch(monday(11, 15), monday(11, 30))])
    #expect(try desk.roomLines() == ["Acme 11:30+30 of 11:00+60 for M1"])

    #expect(try desk.makeRoom([touching]) == nil)

    #expect(try desk.roomLines() == ["Acme 11:00+60"])
    #expect(block.plannedStart == monday(11, 0, second: 40))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
}

@MainActor
@Test func `a block gets its whole time back beside a block it only touches in whole minutes`() throws {
    let desk = try Desk()
    let globex = try desk.plan(desk.globex, monday(11, 0, second: 40), 60)
    try desk.plan(desk.personal, monday(12), 30)

    try desk.makeRoom([roomMeeting("M1", monday(11, 15), monday(11, 45))])
    #expect(try desk.roomLines() == ["Globex 11:45+15 of 11:00+60 for M1", "Personal 12:00+30"])

    #expect(try desk.makeRoom([]) == nil)

    #expect(try desk.roomLines() == ["Globex 11:00+60", "Personal 12:00+30"])
    #expect(globex.plannedStart == monday(11, 0, second: 40))
    #expect(globex.plannedMinutes == 60)
}

// MARK: - Undoing an insert

@MainActor
@Test(arguments: [false, true])
func `undoing an insert gives a block back beside a block it only touches in whole minutes`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let insertion = try formAdd(desk, desk.acme, monday(10, 30), 30, on: day)
    try desk.add(desk.personal, monday(11), 30, on: day)

    #expect(throws: Never.self) { try desk.planner.undo(insertion, now: morning) }

    #expect(try desk.roomLines() == ["Globex 10:00+60", "Personal 11:00+30"])
    #expect(globex.plannedStart == monday(10, 0, second: 23))
    #expect(globex.plannedMinutes == 60)
}

@MainActor
@Test(arguments: [false, true])
func `undoing an insert is refused by a block one minute into the time it gives back`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let insertion = try formAdd(desk, desk.acme, monday(10, 30), 29, on: day)
    try desk.add(desk.personal, monday(10, 59), 30, on: day)
    let before = try desk.roomLines()

    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(10, 59), monday(11, 29))))) {
        try desk.planner.undo(insertion, now: morning)
    }
    #expect(try desk.roomLines() == before)
}
