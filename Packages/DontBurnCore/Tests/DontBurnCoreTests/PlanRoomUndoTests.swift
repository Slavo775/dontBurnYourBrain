@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #207: Undo of an adjustment for meetings puts the plan back and keeps
// the block over those meetings, see ``PlanRoomFixture``.

@MainActor
@Test func `undo puts the split block back over the meeting, and no later run adjusts it for that meeting`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    let adjustment = try #require(try desk.makeRoom([meeting]))
    let copy = try #require(try desk.dayPlan(desk.day(), at: morning).blocks.last)
    #expect(try desk.planner.canUndo(adjustment))

    try desk.planner.undo(adjustment)

    #expect(try desk.roomLines() == ["Acme 10:00+120 kept over K"])
    #expect(try desk.record(copy.id) == nil)
    #expect(try desk.dayPlan(desk.roomDay([meeting]), at: morning).obstacle(for: block) == .meeting(
        stretch(monday(10, 30), monday(11)),
    ))
    #expect(try desk.makeRoom([meeting]) == nil)
    #expect(try desk.roomLines() == ["Acme 10:00+120 kept over K"])

    try desk.makeRoom([meeting, roomMeeting("K2", monday(11, 30), monday(12))])

    #expect(try desk.roomLines() == ["Acme 10:00+90 of 10:00+120 for K2 kept over K"])
}

@MainActor
@Test func `undo brings back a hidden block and puts back both blocks one meeting cut`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 30)
    try desk.plan(desk.globex, monday(10, 45), 75)
    let meeting = roomMeeting("K", monday(10, 5), monday(10, 50))
    let adjustment = try #require(try desk.makeRoom([meeting]))

    try desk.planner.undo(adjustment)

    #expect(try desk.roomLines() == ["Acme 10:00+30 kept over K", "Globex 10:45+75 kept over K"])
    #expect(try desk.plannedLines() == ["Acme 10:00+30 kept over K", "Globex 10:45+75 kept over K"])
    #expect(try desk.makeRoom([meeting]) == nil)
}

@MainActor
@Test func `undo brings back a break's part a later meeting removed, with its identifier, name and memory`() throws {
    let desk = try Desk()
    try desk.planBreak(monday(12), 60)
    let first = roomMeeting("K1", monday(12, 15), monday(12, 30))
    try desk.makeRoom([first])
    let part = try #require(try desk.dayPlan(desk.day(), at: morning).breaks.last)
    let partID = part.id
    let adjustment = try #require(try desk.makeRoom([first, roomMeeting("K2", monday(12, 30), monday(13))]))
    #expect(try desk.record(partID) == nil)

    try desk.planner.undo(adjustment)

    let back = try #require(try desk.record(partID))
    #expect(back.note == "Lunch")
    #expect(back.workspace == nil)
    #expect(try desk.roomLines() == [
        "Break 12:00+15 of 12:00+60 for K1 kept over K2", "Break 12:30+30 of 12:00+60 for K1 kept over K2",
    ])
}

@MainActor
@Test func `undo is refused, changing nothing, once the plan changed since by hand or by a give-back`() throws {
    let byHand = try Desk()
    try byHand.plan(byHand.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    let moved = try #require(try byHand.makeRoom([meeting]))
    let copy = try #require(try byHand.dayPlan(byHand.day(), at: morning).blocks.last)
    try byHand.planner.move(copy, to: monday(11, 15), on: byHand.roomDay([meeting]), now: morning)
    let givenBack = try Desk()
    try givenBack.plan(givenBack.acme, monday(10), 120)
    let gone = try #require(try givenBack.makeRoom([meeting]))
    try givenBack.makeRoom([])

    for (desk, adjustment) in [(byHand, moved), (givenBack, gone)] {
        let lines = try desk.roomLines()
        #expect(try !desk.planner.canUndo(adjustment))
        #expect(throws: DayPlanError.insertChanged) {
            try desk.planner.undo(adjustment)
        }
        #expect(try desk.roomLines() == lines)
    }
    #expect(try byHand.roomLines() == ["Acme 10:00+30", "Acme 11:15+60"])
    #expect(try givenBack.roomLines() == ["Acme 10:00+120"])
}
