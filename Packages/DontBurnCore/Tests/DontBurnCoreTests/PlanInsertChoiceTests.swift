@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #178: the ways into an insert, the key I, a right-click's "Insert
// here…", VoiceOver's "Insert…" and a drag over a planned block, the form
// each opens, and drawing with no planned block, on the day of
// ``Splitting``: Monday in Prague, Acme weekly from 10 to 11 and Globex sync
// from 14 to 14:30, so the free stretches are 8:00–10:00, 11:00–14:00 and
// 14:30 to midnight, each known by its end.

extension Splitting {
    @discardableResult
    func press(_ intent: PlanChoice.Intent) throws -> PlanChoice.Outcome {
        try choice.press(intent, on: day(), planner: desk.planner, now: now)
    }

    /// The form's draft for `item`, as `Block Globex 11:00+45` or `Break - 11:00+30`.
    func draftLine(_ item: NewPlanItem) throws -> String {
        let draft = try day().draft(for: item)
        let clock = prague.dateComponents([.hour, .minute], from: draft.start)
        let start = String(format: "%ld:%02ld", clock.hour ?? 0, clock.minute ?? 0)
        return "\(draft.isBreak ? "Break" : "Block") \(draft.workspace?.name ?? "-") \(start)+\(draft.minutes)"
    }
}

/// The new item whose form `outcome` opens, or `nil`.
private func opened(_ outcome: PlanChoice.Outcome) -> NewPlanItem? {
    if case let .add(item) = outcome {
        item
    } else {
        nil
    }
}

private func isIgnored(_ outcome: PlanChoice.Outcome) -> Bool {
    if case .ignored = outcome {
        true
    } else {
        false
    }
}

// MARK: - The key I and VoiceOver

@MainActor
@Test func `the key I on a planned block opens a new item from its start to its end, on another workspace`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    try splitting.press(.next)
    try splitting.press(.next)
    // Acme weekly at 10:00 has not started at 8:00, so it offers "Count for" and the arrows stop at it first.
    #expect(try splitting.choice.item == .meeting(#require(splitting.meetings.meetings.first).key))
    try splitting.press(.next)
    #expect(splitting.choice.item == .block(acme.id))

    let item = try #require(try opened(splitting.press(.insert)))

    let acmeID = splitting.desk.acme.id
    #expect(item == NewPlanItem(start: monday(11), minutes: nil, end: monday(13), blockWorkspaceID: acmeID))
    #expect(splitting.choice.item == .block(acme.id))
    // Globex's own 45 minutes, so Add shortens Acme.
    #expect(try splitting.draftLine(item) == "Block Globex 11:00+45")
    #expect(try splitting.day().cuts(of: splitting.day().draft(for: item)).map(cutLine)
        == ["Acme shorten - 11:45–13:00 dropped 0+0"])
    // VoiceOver's "Insert…" asks the same, with no time.
    #expect(splitting.choice.insert(into: acme, now: splitting.now) == item)
}

@MainActor
@Test func `the key I on a due block opens at the next quarter hour after now, in its last at the minute`() throws {
    var splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    splitting.now = monday(11, 20)
    splitting.choice.open(.block(acme))

    let item = try #require(try opened(splitting.press(.insert)))
    #expect(item.start == monday(11, 30))
    #expect(item.end == monday(13))
    #expect(try splitting.draftLine(item) == "Block Globex 11:30+45")

    splitting.now = monday(12, 50).addingTimeInterval(30)
    #expect(try opened(splitting.press(.insert))?.start == monday(12, 51))
}

@MainActor
@Test func `the key I is ignored on a missed block, a break, a free stretch and with nothing chosen`() throws {
    var splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 60)
    let lunch = try splitting.desk.addBreak(monday(12), 30, on: splitting.meetings)

    #expect(try isIgnored(splitting.press(.insert)))
    splitting.choice.open(.plannedBreak(lunch))
    #expect(try isIgnored(splitting.press(.insert)))
    #expect(splitting.choice.insert(into: lunch, now: splitting.now) == nil)
    try splitting.press(.next)
    #expect(splitting.choice.item == .opening(monday(14)))
    #expect(try isIgnored(splitting.press(.insert)))

    splitting.now = monday(12)
    splitting.choice.open(.block(acme))
    #expect(try isIgnored(splitting.press(.insert)))
    #expect(splitting.choice.insert(into: acme, now: splitting.now) == nil)
    #expect(splitting.choice.insert(into: acme, at: monday(11, 30), now: splitting.now) == nil)
}

@MainActor
@Test func `the running block takes no insert, as it is not planned`() throws {
    var splitting = try Splitting()
    try splitting.desk.engine.start(splitting.desk.globex, minutes: 60, at: monday(11))
    splitting.now = monday(11, 10)
    let running = try #require(try splitting.desk.engine.runningBlock())

    #expect(splitting.choice.insert(into: running, now: splitting.now) == nil)
    #expect(splitting.choice.insert(into: running, at: monday(11, 30), now: splitting.now) == nil)
}

// MARK: - Which planned item takes an insert

@MainActor
@Test func `a planned or due block takes an insert, and a missed block, a break or the running block none`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 60)
    let lunch = try splitting.desk.addBreak(monday(12), 30, on: splitting.meetings)
    let walk = try splitting.desk.addBreak(monday(13), 15, "Walk", on: splitting.meetings)

    #expect(PlanChoice.takesInsert(.block(acme), now: morning))
    // Due from 11:00 to its last minute, missed at its end.
    #expect(PlanChoice.takesInsert(.block(acme), now: monday(11, 30)))
    #expect(PlanChoice.takesInsert(.block(acme), now: monday(11, 59)))
    #expect(!PlanChoice.takesInsert(.block(acme), now: monday(12)))
    #expect(!PlanChoice.takesInsert(.plannedBreak(lunch), now: morning))
    // A break's record named as a block takes none either.
    #expect(!PlanChoice.takesInsert(.block(lunch), now: morning))
    _ = try splitting.desk.engine.start(plannedBreak: walk, at: monday(13))
    #expect(walk.isStarted)
    #expect(!PlanChoice.takesInsert(.plannedBreak(walk), now: monday(13, 5)))
    try splitting.desk.engine.start(splitting.desk.globex, minutes: 60, at: monday(14, 30))
    let running = try #require(try splitting.desk.engine.runningBlock())
    #expect(!PlanChoice.takesInsert(.block(running), now: monday(14, 40)))
}

// MARK: - A right-click's "Insert here…"

@MainActor
@Test func `a right-click opens at the quarter hour clicked, from the block's start or now, never at its end`() throws {
    var splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 120)
    let choice = splitting.choice

    #expect(choice.insert(into: acme, at: monday(11, 52), now: splitting.now)?.start == monday(11, 45))
    #expect(choice.insert(into: acme, at: monday(12, 59), now: splitting.now)?.start == monday(12, 45))
    #expect(choice.insert(into: acme, at: monday(10, 50), now: splitting.now)?.start == monday(11))
    #expect(choice.insert(into: acme, at: monday(13), now: splitting.now) == nil)
    #expect(choice.item == .block(acme.id))
    // The default length is cut at the block's end.
    let late = try #require(choice.insert(into: acme, at: monday(12, 50), now: splitting.now))
    #expect(try splitting.draftLine(late) == "Block Globex 12:45+15")

    splitting.now = monday(11, 20)
    #expect(choice.insert(into: acme, at: monday(11, 5), now: splitting.now)?.start == monday(11, 30))
    #expect(choice.insert(into: acme, at: monday(12, 20), now: splitting.now)?.start == monday(12, 15))
}

// MARK: - Which workspace the form opens on

@MainActor
@Test func `an insert opens on the first active workspace but the block's, on the block's when none is left`() throws {
    let splitting = try Splitting()
    let acme = try splitting.plan(splitting.desk.acme, monday(11), 60)
    let globex = try splitting.plan(splitting.desk.globex, monday(12), 60)
    let personal = try splitting.plan(splitting.desk.personal, monday(13), 60)
    let choice = splitting.choice

    #expect(try splitting.draftLine(#require(choice.insert(into: acme, now: morning))) == "Block Globex 11:00+45")
    #expect(try splitting.draftLine(#require(choice.insert(into: globex, now: morning))) == "Block Acme 12:00+60")
    #expect(try splitting.draftLine(#require(choice.insert(into: personal, now: morning))) == "Block Acme 13:00+60")
    // Free time keeps today's first choice.
    let free = try #require(try splitting.day().openings.last)
    #expect(try splitting.draftLine(choice.click(at: monday(15), in: free)) == "Block Acme 15:00+60")

    splitting.desk.globex.isArchived = true
    splitting.desk.personal.isArchived = true
    try splitting.desk.context.save()
    #expect(try splitting.draftLine(#require(choice.insert(into: acme, now: morning))) == "Block Acme 11:00+60")
}

// MARK: - A drag over a planned block

@MainActor
@Test func `a drag passes over a planned block, stops at a meeting, and keeps today's first workspace`() throws {
    let splitting = try Splitting()
    try splitting.plan(splitting.desk.acme, monday(11), 60)
    let opening = try #require(try splitting.day().openings.first { $0.interval.end == monday(14) })
    #expect(opening.interval == stretch(monday(12), monday(14)))
    #expect(opening.reach == stretch(monday(11), monday(14)))

    // Up over Acme's hour into Acme weekly, which ends at 11:00.
    #expect(opening.span(from: monday(12, 30), to: monday(10, 20)) == stretch(monday(11), monday(12, 45)))
    let item = splitting.choice.draw(from: monday(12, 40), to: monday(11, 10), in: opening)
    #expect(item == NewPlanItem(start: monday(11, 15), minutes: 90, end: monday(14)))
    #expect(try opened(splitting.press(.open)) == item)
    #expect(try splitting.draftLine(item) == "Block Acme 11:15+90")

    let day = try splitting.day()
    try splitting.choice.add(day.draft(for: item), on: day, planner: splitting.desk.planner, now: morning)
    #expect(try splitting.lines() == ["Acme 11:00+15", "Acme 11:15+90"])
}

// MARK: - With no planned block

@MainActor
@Test func `with no planned block a drag reaches only its own free stretch, and its item changes no block`() throws {
    var splitting = try Splitting()
    try splitting.desk.addBreak(monday(12), 30, on: splitting.meetings)
    try splitting.desk.engine.start(splitting.desk.globex, minutes: 30, at: monday(8, 30))
    splitting.now = monday(8, 30)
    let day = try splitting.day()

    #expect(day.plan.blocks.isEmpty)
    #expect(day.openings.allSatisfy { $0.reach == $0.interval })
    let opening = try #require(day.openings.first { $0.interval.end == monday(12) })
    #expect(opening.span(from: monday(11, 30), to: monday(13)) == stretch(monday(11, 30), monday(12)))
    let item = splitting.choice.draw(from: monday(11), to: monday(11, 44), in: opening)
    #expect(item == NewPlanItem(start: monday(11), minutes: 45, end: monday(12)))
    #expect(day.cuts(of: day.draft(for: item)).isEmpty)

    let planner = splitting.desk.planner
    let insertion = try splitting.choice.add(day.draft(for: item), on: day, planner: planner, now: splitting.now)

    #expect(!insertion.changesBlocks)
    #expect(try splitting.lines() == ["Acme 11:00+45", "Lunch 12:00+30"])
}
