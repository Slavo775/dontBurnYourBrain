@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: moving a planned block, changing its length and removing it. A
// refused change leaves the block as it was, in the store too.

/// The planned blocks as a new context on the desk's store reads them, so a
/// refused change is seen unsaved as well as unmade.
private func storedLines(_ desk: Desk) throws -> [String] {
    try blockLines(blocks(desk.restarted().context))
}

// MARK: - Moving

@Test func `a planned block moves to another gap and keeps its length`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)

    try desk.planner.move(block, to: monday(15), on: mondayMeetings, now: monday(9))

    #expect(try storedLines(desk) == ["Acme 15:00+60"])
}

@Test func `a block moved onto a meeting is refused and stays where it was`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(14), monday(14, 30))))) {
        try desk.planner.move(block, to: monday(13, 45), on: mondayMeetings, now: monday(9))
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try desk.planner.move(block, to: monday(10, 30), on: mondayMeetings, now: monday(9))
    }

    #expect(blockLine(block) == "Acme 11:00+60")
    #expect(try storedLines(desk) == ["Acme 11:00+60"])
}

@Test func `a block may move over its own time, but not onto another planned block`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(12, 30), 60)

    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12, 30), monday(13, 30))))) {
        try desk.planner.move(block, to: monday(12), on: mondayMeetings, now: morning)
    }
    try desk.planner.move(block, to: monday(11, 30), on: mondayMeetings, now: morning)

    #expect(try storedLines(desk) == ["Acme 11:30+60", "Globex 12:30+60"])
}

@Test func `a block cannot move to a start in the past or out of its day`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let now = monday(12)

    #expect(throws: DayPlanError.startInPast) {
        try desk.planner.move(block, to: monday(11, 59), on: mondayMeetings, now: now)
    }
    #expect(throws: DayPlanError.outsideDay) {
        try desk.planner.move(block, to: tuesday(9), on: mondayMeetings, now: now)
    }
    #expect(throws: DayPlanError.outsideDay) {
        try desk.planner.move(block, to: monday(23, 30), on: mondayMeetings, now: now)
    }

    #expect(try storedLines(desk) == ["Acme 11:00+60"])
}

@Test func `a missed block moved ahead is on the plan again and no longer missed`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(9), 30)
    let now = monday(12)
    #expect(try blockLines(desk.dayPlan(at: now).missed) == ["Acme 9:00+30"])

    try desk.planner.move(block, to: now, on: mondayMeetings, now: now)

    let plan = try desk.dayPlan(at: now)
    #expect(plan.missed.isEmpty)
    #expect(plan.due === block)
}

// MARK: - Changing the length

@Test func `a planned block's length changes and its start stays`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)

    try desk.planner.changeLength(of: block, to: 90, on: mondayMeetings, now: morning)
    #expect(try storedLines(desk) == ["Acme 11:00+90"])

    try desk.planner.changeLength(of: block, to: 15, on: mondayMeetings, now: morning)
    #expect(try storedLines(desk) == ["Acme 11:00+15"])
}

@Test func `a length that would reach a meeting or a planned block, or leave the day, is refused`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(13), 30)
    func change(_ minutes: Int) throws {
        try desk.planner.changeLength(of: block, to: minutes, on: mondayMeetings, now: morning)
    }

    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(13), monday(13, 30))))) { try change(121) }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(14), monday(14, 30))))) { try change(200) }
    #expect(throws: DayPlanError.outsideDay) { try change(13 * 60 + 1) }
    #expect(throws: DayPlanError.invalidMinutes) { try change(0) }
    #expect(try storedLines(desk) == ["Acme 11:00+60", "Globex 13:00+30"])

    try change(120)
    #expect(try storedLines(desk) == ["Acme 11:00+120", "Globex 13:00+30"])
}

@Test func `a due block may be shortened or lengthened while its new end lies after now`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let now = monday(11, 15)
    #expect(try desk.dayPlan(at: now).due === block)

    try desk.planner.changeLength(of: block, to: 30, on: mondayMeetings, now: now)
    #expect(try storedLines(desk) == ["Acme 11:00+30"])

    try desk.planner.changeLength(of: block, to: 120, on: mondayMeetings, now: now)
    #expect(try storedLines(desk) == ["Acme 11:00+120"])
    #expect(try desk.dayPlan(at: now).due === block)
}

@Test func `a new length that ends a due block at or before now is refused, and nothing is saved`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    func change(_ minutes: Int, at now: Date) throws {
        try desk.planner.changeLength(of: block, to: minutes, on: mondayMeetings, now: now)
    }

    #expect(throws: DayPlanError.endInPast) { try change(15, at: monday(11, 15)) }
    #expect(throws: DayPlanError.endInPast) { try change(5, at: monday(11, 15)) }
    #expect(throws: DayPlanError.invalidMinutes) { try change(0, at: monday(11, 15)) }
    #expect(try storedLines(desk) == ["Acme 11:00+60"])

    try change(16, at: monday(11, 16) - 1)
    #expect(try storedLines(desk) == ["Acme 11:00+16"])
}

@Test func `lengthening a due block onto a meeting, a planned block or past midnight is still refused`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(9), 30)
    try desk.add(desk.globex, monday(11), 60)
    let now = monday(9, 10)
    func change(_ minutes: Int) throws {
        try desk.planner.changeLength(of: block, to: minutes, on: mondayMeetings, now: now)
    }

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) { try change(90) }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) { try change(150) }
    #expect(throws: DayPlanError.outsideDay) { try change(15 * 60 + 1) }
    // Due at 12:10, with nothing but Globex's 13:00 block within reach of 90 minutes.
    let noon = try desk.add(desk.acme, monday(12), 30)
    try desk.add(desk.globex, monday(13), 60)
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(13), monday(14))))) {
        try desk.planner.changeLength(of: noon, to: 90, on: mondayMeetings, now: monday(12, 10))
    }
    #expect(try storedLines(desk) == ["Acme 9:00+30", "Globex 11:00+60", "Acme 12:00+30", "Globex 13:00+60"])

    try change(60)
    #expect(try storedLines(desk) == ["Acme 9:00+60", "Globex 11:00+60", "Acme 12:00+30", "Globex 13:00+60"])
}

@Test func `a due block still cannot move to a start before now`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    let now = monday(11, 15)

    #expect(throws: DayPlanError.startInPast) {
        try desk.planner.move(block, to: monday(11, 5), on: mondayMeetings, now: now)
    }
    #expect(throws: DayPlanError.startInPast) {
        try desk.planner.move(block, to: now - 1, on: mondayMeetings, now: now)
    }

    #expect(try storedLines(desk) == ["Acme 11:00+60"])
}

@Test func `a missed block lengthened to end after now is due again, and one ending at now is refused`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 30)
    let now = monday(12)
    #expect(try blockLines(desk.dayPlan(at: now).missed) == ["Acme 11:00+30"])

    #expect(throws: DayPlanError.endInPast) {
        try desk.planner.changeLength(of: block, to: 60, on: mondayMeetings, now: now)
    }
    try desk.planner.changeLength(of: block, to: 90, on: mondayMeetings, now: now)

    let plan = try desk.dayPlan(at: now)
    #expect(plan.missed.isEmpty)
    #expect(plan.due === block)
}

// MARK: - Removing

@Test func `removing a planned block deletes it at any moment, a missed one too`() throws {
    let desk = try Desk()
    let missed = try desk.add(desk.acme, monday(9), 30)
    let later = try desk.add(desk.globex, monday(15), 45)
    let now = monday(12)

    try desk.planner.remove(missed)
    #expect(try blockLines(desk.dayPlan(at: now).blocks) == ["Globex 15:00+45"])
    #expect(try desk.dayPlan(at: now).missed.isEmpty)

    try desk.planner.remove(later)
    #expect(try blocks(desk.restarted().context).isEmpty)
}

@Test func `a removed block frees its time for another`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)

    try desk.planner.remove(block)
    try desk.add(desk.globex, monday(11), 45)

    #expect(try storedLines(desk) == ["Globex 11:00+45"])
}

@Test func `a block that was started or removed cannot be moved, changed or removed`() throws {
    let desk = try Desk()
    let started = try desk.add(desk.acme, monday(11), 60)
    let removed = try desk.add(desk.globex, monday(15), 45)
    try desk.engine.start(planned: started, at: monday(11))
    try desk.planner.remove(removed)

    for block in [started, removed] {
        #expect(throws: DayPlanError.notPlanned) {
            try desk.planner.move(block, to: monday(16), on: mondayMeetings, now: monday(11))
        }
        #expect(throws: DayPlanError.notPlanned) {
            try desk.planner.changeLength(of: block, to: 30, on: mondayMeetings, now: monday(11))
        }
        #expect(throws: DayPlanError.notPlanned) { try desk.planner.remove(block) }
    }

    #expect(started.state == .running)
    #expect(try storedLines(desk) == ["Acme 11:00+60"])
}
