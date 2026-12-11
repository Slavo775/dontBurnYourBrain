@testable import DontBurnCore
import Foundation
import Observation
import SwiftData
import Synchronization
import Testing

// Card #133: what Today's keys, clicks and VoiceOver actions choose on the
// timeline, on Monday 7 December 2026 in Prague at 8:00, with the working day
// from 9:00 to 17:00, Acme weekly from 10 to 11 and Globex sync from 14 to
// 14:30. Its free stretches are 8:00–10:00, 11:00–14:00 and 14:30 to
// midnight, each known by its end. Both meetings have not started, so each
// offers "Count for" and is among the items the arrow keys go through.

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

    /// Adds `item` as its form opens it, unchanged, as Add does.
    func add(_ item: NewPlanItem) throws {
        let day = try day()
        try choice.add(day.draft(for: item), on: day, planner: desk.planner, now: morning)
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

/// The new item whose form `outcome` opens, or `nil`.
private func newItem(_ outcome: PlanChoice.Outcome) -> NewPlanItem? {
    if case let .add(item) = outcome {
        item
    } else {
        nil
    }
}

@MainActor
@Test func `a block added from a free stretch's form is chosen, and the keys then change it`() throws {
    let timeline = try Timeline()

    try timeline.press(.next)
    try timeline.press(.next)
    #expect(timeline.choice.item == .meeting(choiceMeetings[0].key))
    try timeline.press(.next)
    #expect(timeline.choice.item == .opening(monday(14)))
    let new = try #require(try newItem(timeline.press(.open)))
    #expect(new == NewPlanItem(start: monday(11), minutes: nil, end: monday(14)))
    try timeline.add(new)
    let added = try timeline.block(at: monday(11))

    #expect(try timeline.lines() == ["Acme 11:00+60"])
    #expect(timeline.choice.item == .block(added.id))
    #expect(timeline.choice.selection == nil)
    #expect(try isPlanned(timeline.press(.longer)))
    #expect(try timeline.lines() == ["Acme 11:00+75"])
    #expect(try isPlanned(timeline.press(.moveLater)))
    #expect(try timeline.lines() == ["Acme 11:15+75"])
    guard case let .edit(.block(block)) = try timeline.press(.open) else {
        Issue.record("Return on the new block opens no form")
        return
    }
    #expect(block.id == added.id)
}

@MainActor
@Test func `four adds in a row each choose their own new block, which the next keys change`() throws {
    let timeline = try Timeline()
    // The free stretch before Acme weekly, then the weekly itself.
    try timeline.press(.next)
    try timeline.press(.next)

    for _ in 0 ..< 4 {
        try timeline.press(.next)
        try timeline.add(#require(try newItem(timeline.press(.open))))
        try timeline.press(.shorter)
    }

    // Each in the free stretch left before the sync, Acme's default hour cut to it, then a quarter shorter.
    #expect(try timeline.lines() == ["Acme 11:00+45", "Acme 11:45+45", "Acme 12:30+45", "Acme 13:15+30"])
    #expect(try timeline.choice.item == .block(timeline.block(at: monday(13, 15)).id))
}

@MainActor
@Test func `a move or a change of length chooses its block, and a removal or Escape chooses nothing`() throws {
    let timeline = try Timeline()
    let acme = try timeline.desk.add(timeline.desk.acme, monday(11), 60)
    let globex = try timeline.desk.add(timeline.desk.globex, monday(15), 45)
    let choice = timeline.choice

    try choice.move(.block(acme), by: 15, on: timeline.day(), planner: timeline.desk.planner, now: morning)
    #expect(choice.item == .block(acme.id))
    try choice.changeLength(
        of: .block(globex), by: -15, on: timeline.day(), planner: timeline.desk.planner, now: morning,
    )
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

    let last = try #require(try timeline.day().openings.last)
    try timeline.add(choice.click(at: monday(14, 30), in: last))
    #expect(try choice.item == .block(timeline.block(at: monday(14, 30)).id))
    choice.open(.block(acme))
    #expect(choice.item == .block(acme.id))
    try choice.remove(.block(acme), planner: timeline.desk.planner)
    #expect(choice.item == nil)
}

@MainActor
@Test func `the arrows go through blocks, meetings and free stretches in time order and stop at both ends`() throws {
    let timeline = try Timeline()
    let acme = try timeline.desk.add(timeline.desk.acme, monday(12), 60)
    let order: [PlanChoice.Item] = [
        .opening(monday(10)), .meeting(choiceMeetings[0].key), .opening(monday(12)), .block(acme.id),
        .opening(monday(14)), .meeting(choiceMeetings[1].key), .opening(tuesday(0)),
    ]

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
    try timeline.press(.next)
    #expect(timeline.choice.item == .block(acme.id))
    try timeline.desk.planner.remove(acme)
    try timeline.press(.next)
    #expect(timeline.choice.item == .opening(monday(10)))
}

@MainActor
@Test func `with nothing on the plan and less than 15 minutes left of the day the keys are ignored`() throws {
    let timeline = try Timeline()
    let now = monday(23, 50)
    // No meetings: an untaken one that is over offers "Add as meeting", so the keys would choose it.
    let late = try timeline.desk.planningDay([], at: now)

    #expect(late.openings.isEmpty)
    for intent in [PlanChoice.Intent.previous, .next, .open, .remove, .dismiss] {
        #expect(try isIgnored(timeline.choice.press(intent, on: late, planner: timeline.desk.planner, now: now)))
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
@Test func `clearing chooses nothing and drops the selection`() throws {
    let timeline = try Timeline()
    try timeline.press(.next)
    #expect(timeline.choice.selection != nil)

    timeline.choice.clear()

    #expect(timeline.choice.item == nil)
    #expect(timeline.choice.selection == nil)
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
