@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Cards #177 and #178 together: notes on the day of ``Splitting``. An item
// put inside a planned block keeps its own note as one line, each part of
// the block keeps the block's note, and an undo brings the note back.

private extension Splitting {
    /// Plans two hours of Acme from 11:00 with a note.
    @discardableResult
    func planNotedAcme() throws -> TimeBlock {
        try desk.planner.add(
            desk.acme, at: monday(11), minutes: 120, note: "Review the checkout PR", on: meetings, now: morning,
        )
    }

    /// Adds as the form's Add does a block of `workspace`, or a break with
    /// none, from `start` for `minutes`, with `note` in the form's Note row.
    @discardableResult
    func insert(_ workspace: Workspace?, _ start: Date, _ minutes: Int, note: String) throws -> PlanInsertion {
        let draft = PlanDraft(
            isBreak: workspace == nil, start: start, minutes: minutes, workspace: workspace, project: nil,
            issue: nil, rhythm: .workspaceDefault, name: note,
        )
        return try choice.add(draft, on: day(), planner: desk.planner, now: now)
    }

    /// The day's blocks and breaks in time order, each as ``lines()`` gives
    /// it, then `|` and its note.
    func notedLines() throws -> [String] {
        let plan = try day().plan
        let items = plan.blocks.map { (start: $0.plannedStart, line: "\(blockLine($0)) | \($0.note)") }
            + plan.breaks.map { (start: $0.plannedStart, line: "\(breakLine($0)) | \($0.note)") }
        return items.sorted { $0.start < $1.start }.map(\.line)
    }
}

@MainActor
@Test func `a block planned with a note keeps it as one line, trimmed`() throws {
    let splitting = try Splitting()

    let block = try splitting.desk.planner.add(
        splitting.desk.acme, at: monday(11), minutes: 60, note: "  Review the\ncheckout PR ",
        on: splitting.meetings, now: morning,
    )

    #expect(block.note == "Review the checkout PR")
    #expect(try splitting.notedLines() == ["Acme 11:00+60 | Review the checkout PR"])
}

@MainActor
@Test func `a block put inside a noted block keeps its own note as one line, and both parts keep the block's`() throws {
    let splitting = try Splitting()
    let acme = try splitting.planNotedAcme()

    try splitting.insert(splitting.desk.globex, monday(11, 45), 30, note: "  Pair on\nthe import ")

    #expect(try splitting.notedLines() == [
        "Acme 11:00+45 | Review the checkout PR",
        "Globex 11:45+30 | Pair on the import",
        "Acme 12:15+45 | Review the checkout PR",
    ])
    #expect(try splitting.day().plan.blocks.first?.id == acme.id)
}

@MainActor
@Test func `a break put inside a noted block keeps its name as one line, not only trimmed`() throws {
    let splitting = try Splitting()
    try splitting.planNotedAcme()

    let insertion = try splitting.insert(nil, monday(11, 45), 30, note: "  Walk\nthe dog ")

    #expect(try splitting.notedLines() == [
        "Acme 11:00+45 | Review the checkout PR",
        "Walk the dog 11:45+30 | Walk the dog",
        "Acme 12:15+45 | Review the checkout PR",
    ])
    guard case let .plannedBreak(made) = insertion.item else {
        Testing.Issue.record("The insert made a block, not a break")
        return
    }
    #expect(made.note == "Walk the dog")
}

@MainActor
@Test func `a noted block cut at its start or its end keeps its note on the part that stays`() throws {
    let splitting = try Splitting()
    try splitting.planNotedAcme()

    try splitting.insert(splitting.desk.globex, monday(11), 30, note: "Pair on the import")
    try splitting.insert(nil, monday(12, 30), 30, note: "Lunch")

    #expect(try splitting.notedLines() == [
        "Globex 11:00+30 | Pair on the import",
        "Acme 11:30+60 | Review the checkout PR",
        "Lunch 12:30+30 | Lunch",
    ])
}

@MainActor
@Test func `undo of a split brings the noted block back whole with its note`() throws {
    let splitting = try Splitting()
    let acme = try splitting.planNotedAcme()
    let insertion = try splitting.insert(nil, monday(11, 45), 30, note: "Walk the dog")

    try splitting.undo(insertion)

    #expect(try splitting.notedLines() == ["Acme 11:00+120 | Review the checkout PR"])
    #expect(try splitting.day().plan.blocks.map(\.id) == [acme.id])
}

@MainActor
@Test func `undo of a replace brings the noted block back with its note`() throws {
    let splitting = try Splitting()
    let acme = try splitting.planNotedAcme()
    let insertion = try splitting.insert(splitting.desk.globex, monday(11), 120, note: "Pair on the import")
    #expect(try splitting.stored(acme.id) == nil)

    try splitting.undo(insertion)

    #expect(try splitting.notedLines() == ["Acme 11:00+120 | Review the checkout PR"])
    #expect(try splitting.stored(acme.id)?.note == "Review the checkout PR")
}

@MainActor
@Test func `a note changed on a part since the insert refuses its undo, and nothing changes`() throws {
    let splitting = try Splitting()
    try splitting.planNotedAcme()
    let insertion = try splitting.insert(nil, monday(11, 45), 30, note: "Walk the dog")
    let after = try #require(try splitting.day().plan.blocks.last)
    after.note = "Write the release notes"
    try splitting.desk.context.save()

    #expect(throws: DayPlanError.insertChanged) { try splitting.undo(insertion) }

    #expect(try splitting.notedLines() == [
        "Acme 11:00+45 | Review the checkout PR",
        "Walk the dog 11:45+30 | Walk the dog",
        "Acme 12:15+45 | Write the release notes",
    ])
}
