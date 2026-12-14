@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #207, round 2: an item shorter than 15 minutes that meetings hid comes
// back whole once no meeting takes its time, a hidden break refuses changes,
// and an original comes back over another item that now lies on its time,
// see ``PlanRoomFixture``.

extension Desk {
    /// Every stored block and break, by identifier.
    func recordIDs() throws -> Set<UUID> {
        try Set(context.fetch(FetchDescriptor<TimeBlock>()).map(\.id))
    }

    /// Makes room for `events` on Monday at 9:00 a second time, and whether
    /// that ran with nothing to show and left an unsaved change of its own
    /// unsaved, so it saved nothing.
    func savesNothing(_ events: [CalendarEvent], skips: MeetingSkips = MeetingSkips()) throws -> Bool {
        personal.name = "Personal side"
        defer { personal.name = "Personal" }
        let adjustment = try makeRoom(events, skips: skips, at: monday(9))
        return adjustment == nil && context.hasChanges
    }
}

/// A meeting from 10:05 to 12:30 in the Acme calendar, over the end of a
/// 10-minute block from 10:00 and all of a 5-minute break from 12:00.
private let long = roomMeeting("K", monday(10, 5), monday(12, 30))

/// A desk with a 10-minute Acme block from 10:00 and a 5-minute break from
/// 12:00, both hidden by ``long``.
private func shortItemsHidden() throws -> Desk {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 10)
    try desk.planBreak(monday(12), 5)
    try desk.makeRoom([long])
    return desk
}

// MARK: - Coming back

@MainActor
@Test(arguments: MeetingGoing.allCases)
func `a short block and break a meeting hid come back whole, keeping their records`(going: MeetingGoing) throws {
    let desk = try shortItemsHidden()
    let ids = try desk.recordIDs()
    #expect(try desk.roomLines() == ["Acme 10:00+10 hidden of 10:00+10 for K", "Break 12:00+5 hidden of 12:00+5 for K"])

    #expect(try going.makeRoom(for: long, on: desk, at: monday(9)) == nil)

    #expect(try desk.roomLines() == ["Acme 10:00+10", "Break 12:00+5"])
    #expect(try desk.plannedLines() == ["Acme 10:00+10", "Break 12:00+5"])
    #expect(try desk.recordIDs() == ids)
}

@MainActor
@Test func `after a short item came back, running again saves nothing`() throws {
    let desk = try shortItemsHidden()
    try desk.makeRoom([])

    #expect(try desk.savesNothing([]))
    #expect(try desk.savesNothing([roomMeeting("K", monday(10, 5), monday(12, 30), answer: .declined)]))
    #expect(try desk.savesNothing([long], skips: notGoingMark("K")))
    #expect(try desk.roomLines() == ["Acme 10:00+10", "Break 12:00+5"])
}

@MainActor
@Test func `a moved meeting gives short items back whole, then makes room at its new time`() throws {
    let desk = try shortItemsHidden()
    try desk.plan(desk.globex, monday(14), 60)
    let ids = try desk.recordIDs()
    let moved = roomMeeting("K", monday(14), monday(14, 30))

    let adjustment = try desk.makeRoom([moved])

    #expect(adjustment?.meetings == [stretch(monday(14), monday(14, 30))])
    #expect(try desk.roomLines() == ["Acme 10:00+10", "Break 12:00+5", "Globex 14:30+30 of 14:00+60 for K"])
    #expect(try desk.recordIDs() == ids)
    #expect(try desk.savesNothing([moved]))
}

@MainActor
@Test func `a short item stays hidden while a meeting still takes its time, and comes back once none does`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 10)
    try desk.planBreak(monday(12), 5)
    let staying = [roomMeeting("K2", monday(10, 5), monday(10, 20)), roomMeeting("L2", monday(12), monday(12, 10))]
    try desk.makeRoom([roomMeeting("K1", monday(10), monday(10, 30)), roomMeeting("L1", monday(11, 55), monday(12, 30))]
        + staying)

    try desk.makeRoom(staying)

    #expect(try desk.roomLines() == [
        "Acme 10:00+10 hidden of 10:00+10 for K2", "Break 12:00+5 hidden of 12:00+5 for L2",
    ])
    #expect(try desk.plannedLines().isEmpty)
    #expect(try desk.savesNothing(staying))

    try desk.makeRoom([])

    #expect(try desk.roomLines() == ["Acme 10:00+10", "Break 12:00+5"])
}

// MARK: - A hidden break

/// A change to a break that meetings hid, through a reference a view still holds.
enum HiddenBreakChange: CaseIterable, Sendable {
    case move
    case length
    case form
    case remove
    case start

    func apply(to hidden: TimeBlock, on desk: Desk) throws {
        let day = desk.day()
        switch self {
        case .move:
            try desk.planner.move(hidden, to: monday(13), on: day, now: morning)
        case .length:
            try desk.planner.changeLength(of: hidden, to: 15, on: day, now: morning)
        case .form:
            var draft = PlanDraft(hidden)
            draft.start = monday(13)
            draft.name = "Walk"
            try desk.planner.change(hidden, to: draft, on: day, now: morning)
        case .remove:
            try desk.planner.remove(hidden)
        case .start:
            _ = try desk.engine.start(plannedBreak: hidden, at: monday(12))
        }
    }
}

@MainActor
@Test(arguments: HiddenBreakChange.allCases)
func `a change to a hidden break is refused, and the break stays hidden as it was`(change: HiddenBreakChange) throws {
    let desk = try Desk()
    let lunch = try desk.planBreak(monday(12), 30)
    try desk.makeRoom([roomMeeting("K", monday(12), monday(12, 30))])
    let lines = try desk.roomLines()

    #expect(throws: DayPlanError.breakNotPlanned) {
        try change.apply(to: lunch, on: desk)
    }

    #expect(lines == ["Break 12:00+30 hidden of 12:00+30 for K"])
    #expect(try desk.roomLines() == lines)
    #expect(lunch.note == "Lunch")
    #expect(try desk.makeRoom([]) == nil)
    #expect(try desk.roomLines() == ["Break 12:00+30"])
}

@MainActor
@Test func `a change to a hidden block is refused as for any block not planned`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 30)
    try desk.makeRoom([roomMeeting("K", monday(10), monday(10, 30))])

    #expect(throws: DayPlanError.notPlanned) {
        try desk.planner.move(block, to: monday(13), on: desk.day(), now: morning)
    }
    #expect(throws: DayPlanError.notPlanned) {
        try desk.planner.remove(block)
    }
    #expect(try desk.roomLines() == ["Acme 10:00+30 hidden of 10:00+30 for K"])
}

// MARK: - Over another item

@MainActor
@Test func `an original comes back at its whole time over another item that now lies on all of it`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 10)
    let meeting = roomMeeting("K", monday(10), monday(10, 30))
    try desk.makeRoom([meeting])
    // Planned on another Mac while this one hid the block, so no check saw both.
    let other = try desk.stored(desk.globex, monday(10), 30)

    try desk.makeRoom([], at: monday(9))

    #expect(try desk.roomLines().sorted() == ["Acme 10:00+10", "Globex 10:00+30"])
    let plan = try desk.dayPlan(desk.day(), at: monday(9))
    #expect(Set(plan.blocks.map(\.id)) == [block.id, other.id])
    #expect(plan.obstacle(for: block) == .plannedBlock(stretch(monday(10), monday(10, 30))))
    #expect(plan.obstacle(for: other) == .plannedBlock(stretch(monday(10), monday(10, 10))))
    #expect(try desk.savesNothing([]))
}

@MainActor
@Test func `an original comes back around an item planned on part of its time, with no drop`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 10)
    let meeting = roomMeeting("K", monday(10, 5), monday(10, 30))
    try desk.makeRoom([meeting])
    // The hidden block is in no plan, so a break fits where its dropped part was.
    try desk.planner.addBreak(at: monday(10), minutes: 5, on: desk.roomDay([meeting]), now: morning)

    try desk.makeRoom([], at: monday(9))

    #expect(try desk.roomLines() == ["Break 10:00+5", "Acme 10:05+5"])
    #expect(try desk.savesNothing([]))
}
