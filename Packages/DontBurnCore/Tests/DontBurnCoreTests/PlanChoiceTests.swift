@testable import DontBurnCore
import Foundation
import Observation
import SwiftData
import Synchronization
import Testing

// Card #133: what Today's keys, clicks and VoiceOver actions choose on the
// timeline, on Monday 7 December 2026 in Prague at 8:00, with the working day
// from 9:00 to 17:00, Acme weekly from 10 to 11 and Globex sync from 14 to
// 14:30. Its gaps are 9:00–10:00, 11:00–14:00 and 14:30–17:00, each known by
// its end.

private let choiceMeetings = [
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects),
]

@MainActor
private struct Timeline {
    let desk: Desk
    let choice = PlanChoice()

    init() throws {
        desk = try Desk()
    }

    /// The day as Today reads it again after each change.
    func day() throws -> PlanningDay {
        try desk.planningDay(choiceMeetings)
    }

    @discardableResult
    func press(_ intent: PlanChoice.Intent) throws -> PlanChoice.Outcome {
        try choice.press(intent, on: day(), planner: desk.planner, now: morning)
    }

    /// The day's blocks as `Workspace start+minutes`.
    func lines() throws -> [String] {
        try day().plan.blocks.map(blockLine)
    }

    /// The block of `day()` that starts at `start`.
    func block(at start: Date) throws -> TimeBlock {
        try #require(try day().plan.blocks.first { $0.plannedStart == start })
    }
}

private func isChosen(_ outcome: PlanChoice.Outcome) -> Bool {
    if case .chosen = outcome {
        true
    } else {
        false
    }
}

private func isPlanned(_ outcome: PlanChoice.Outcome) -> Bool {
    if case .planned = outcome {
        true
    } else {
        false
    }
}

private func isIgnored(_ outcome: PlanChoice.Outcome) -> Bool {
    if case .ignored = outcome {
        true
    } else {
        false
    }
}

@MainActor
@Test func `a block added from a gap's popover is chosen, and a closing popover leaves it chosen`() throws {
    let timeline = try Timeline()

    try timeline.press(.next)
    try timeline.press(.next)
    #expect(timeline.choice.item == .opening(monday(14)))
    #expect(try isChosen(timeline.press(.open)))
    #expect(timeline.choice.asking == monday(14))
    try timeline.press(.next)
    #expect(try isPlanned(timeline.press(.open)))
    let added = try timeline.block(at: monday(11))

    #expect(try timeline.lines() == ["Globex 11:00+45"])
    #expect(timeline.choice.item == .block(added.id))
    #expect(timeline.choice.asking == nil)
    // The gap left after the block keeps the old gap's id, its end, as the popover's setter passes it.
    timeline.choice.closeOffer(of: monday(14))
    #expect(timeline.choice.item == .block(added.id))
    #expect(try isPlanned(timeline.press(.longer)))
    #expect(try timeline.lines() == ["Globex 11:00+60"])
    #expect(try isPlanned(timeline.press(.moveLater)))
    #expect(try timeline.lines() == ["Globex 11:15+60"])
    guard case let .edit(block) = try timeline.press(.open) else {
        Issue.record("Return on the new block opens no form")
        return
    }
    #expect(block.id == added.id)
}

@MainActor
@Test func `four adds in a row each choose their own new block, which the next keys change`() throws {
    let timeline = try Timeline()
    try timeline.press(.next)

    for _ in 0 ..< 4 {
        try timeline.press(.next)
        try timeline.press(.open)
        try timeline.press(.open)
        try timeline.press(.shorter)
    }

    // Each in the gap left before the sync, Acme's default hour cut to it, then a quarter shorter.
    #expect(try timeline.lines() == ["Acme 11:00+45", "Acme 11:45+45", "Acme 12:30+45", "Acme 13:15+30"])
    #expect(try timeline.choice.item == .block(timeline.block(at: monday(13, 15)).id))
}

@MainActor
@Test func `a move or a change of length chooses its block, and a removal or Escape chooses nothing`() throws {
    let timeline = try Timeline()
    let acme = try timeline.desk.add(timeline.desk.acme, monday(11), 60)
    let globex = try timeline.desk.add(timeline.desk.globex, monday(15), 45)
    let choice = timeline.choice

    try choice.move(acme, by: 15, on: timeline.day(), planner: timeline.desk.planner, now: morning)
    #expect(choice.item == .block(acme.id))
    try choice.changeLength(of: globex, by: -15, on: timeline.day(), planner: timeline.desk.planner, now: morning)
    #expect(choice.item == .block(globex.id))
    #expect(try timeline.lines() == ["Acme 11:15+60", "Globex 15:00+30"])

    try timeline.press(.remove)
    #expect(choice.item == nil)
    #expect(try timeline.lines() == ["Acme 11:15+60"])
    #expect(try isIgnored(timeline.press(.remove)))

    try timeline.press(.next)
    #expect(try isChosen(timeline.press(.dismiss)))
    #expect(choice.item == nil)
    #expect(try isIgnored(timeline.press(.dismiss)))
    #expect(try isIgnored(timeline.press(.remove)))

    let offer = try #require(try timeline.day().openings.last?.offers.last)
    try choice.add(offer, on: timeline.day(), planner: timeline.desk.planner, now: morning)
    #expect(try choice.item == .block(timeline.block(at: monday(14, 30)).id))
    choice.open(acme)
    #expect(choice.item == .block(acme.id))
    try choice.remove(acme, planner: timeline.desk.planner)
    #expect(choice.item == nil)
}

@MainActor
@Test func `the arrow keys go through blocks and gaps in time order and stop at both ends`() throws {
    let timeline = try Timeline()
    let acme = try timeline.desk.add(timeline.desk.acme, monday(12), 60)
    let order: [PlanChoice.Item] = [.opening(monday(10)), .opening(monday(12)), .block(acme.id), .opening(monday(14)),
                                    .opening(monday(17))]

    #expect(try PlanChoice.items(of: timeline.day()) == order)
    #expect(try PlanChoice.block(.block(acme.id), in: timeline.day())?.id == acme.id)
    #expect(try PlanChoice.block(.opening(monday(12)), in: timeline.day()) == nil)

    try timeline.press(.previous)
    #expect(timeline.choice.item == order.last)
    try timeline.press(.next)
    #expect(timeline.choice.item == order.last)
    for item in order.reversed().dropFirst() {
        try timeline.press(.previous)
        #expect(timeline.choice.item == item)
    }
    try timeline.press(.previous)
    #expect(timeline.choice.item == order.first)
    // A chosen block removed another way, as by its form, counts as nothing chosen.
    try timeline.press(.next)
    try timeline.press(.next)
    #expect(timeline.choice.item == .block(acme.id))
    try timeline.desk.planner.remove(acme)
    try timeline.press(.next)
    #expect(timeline.choice.item == .opening(monday(10)))
}

@MainActor
@Test func `with nothing on the plan and no gap the keys are ignored`() throws {
    let timeline = try Timeline()
    let late = try timeline.desk.planningDay(choiceMeetings, at: monday(18))

    for intent in [PlanChoice.Intent.previous, .next, .open, .remove, .dismiss] {
        #expect(try isIgnored(timeline.choice.press(intent, on: late, planner: timeline.desk.planner, now: monday(18))))
    }
    #expect(timeline.choice.item == nil)
}

@MainActor
@Test func `a refused change throws why, changes nothing and keeps the block chosen`() throws {
    let timeline = try Timeline()
    try timeline.desk.add(timeline.desk.acme, monday(11), 60)
    try timeline.desk.add(timeline.desk.globex, monday(12), 15)
    try timeline.press(.next)
    try timeline.press(.next)
    let acme = try timeline.block(at: monday(11))
    #expect(timeline.choice.item == .block(acme.id))

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try timeline.press(.moveEarlier)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(12), monday(12, 15))))) {
        try timeline.press(.longer)
    }
    try timeline.press(.next)
    #expect(throws: DayPlanError.invalidMinutes) {
        try timeline.press(.shorter)
    }
    #expect(try timeline.lines() == ["Acme 11:00+60", "Globex 12:00+15"])
    #expect(try timeline.choice.item == .block(timeline.block(at: monday(12)).id))
}

@MainActor
@Test func `in the popover the arrows choose a workspace, Escape closes it, and other keys are ignored`() throws {
    let timeline = try Timeline()
    try timeline.press(.next)
    try timeline.press(.open)

    #expect(timeline.choice.asking == monday(10))
    try timeline.press(.previous)
    #expect(timeline.choice.offer == 0)
    try timeline.press(.next)
    try timeline.press(.next)
    try timeline.press(.next)
    #expect(timeline.choice.offer == 2)
    for intent in [PlanChoice.Intent.moveEarlier, .moveLater, .shorter, .longer, .remove] {
        #expect(try isIgnored(timeline.press(intent)))
    }
    #expect(timeline.choice.asking == monday(10))
    #expect(try isChosen(timeline.press(.dismiss)))
    #expect(timeline.choice.asking == nil)
    #expect(timeline.choice.item == .opening(monday(10)))
    // Asking again starts at the first workspace, and closing another gap's popover leaves this one open.
    try timeline.press(.open)
    #expect(timeline.choice.offer == 0)
    timeline.choice.closeOffer(of: monday(14))
    #expect(timeline.choice.asking == monday(10))
    try timeline.press(.open)
    #expect(try timeline.lines() == ["Acme 9:00+60"])
}

@MainActor
@Test func `a popover whose gap is gone stops holding the keys`() throws {
    let timeline = try Timeline()
    try timeline.press(.next)
    try timeline.press(.open)
    try timeline.desk.add(timeline.desk.personal, monday(9), 60)

    #expect(try isChosen(timeline.press(.next)))

    #expect(timeline.choice.asking == nil)
    #expect(try timeline.choice.item == .block(timeline.block(at: monday(9)).id))
}

@MainActor
@Test func `clearing chooses nothing and closes the popover`() throws {
    let timeline = try Timeline()
    try timeline.press(.next)
    try timeline.press(.open)
    try timeline.press(.next)

    timeline.choice.clear()

    #expect(timeline.choice.item == nil)
    #expect(timeline.choice.asking == nil)
    #expect(timeline.choice.offer == 0)
}

@MainActor
@Test func `a change of the choice is observed, so the timeline draws it`() throws {
    let timeline = try Timeline()
    let changed = Mutex(false)
    withObservationTracking {
        _ = timeline.choice.item
    } onChange: {
        changed.withLock { $0 = true }
    }

    try timeline.press(.next)

    let didChange = changed.withLock { $0 }
    #expect(didChange)
}
