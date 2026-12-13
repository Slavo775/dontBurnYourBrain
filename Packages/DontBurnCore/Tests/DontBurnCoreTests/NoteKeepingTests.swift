@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #177: a note written on a block, planned or started by hand, reaches
// every work entry of it, through a start, a pause, a break, a change of
// issue and its end. A break taken with a note keeps it on its break entry.
// A planned item's form shows its note and saves it, and the entry sheet
// saves a changed note as one line.

/// The kinds and notes of every entry, earliest first, such as `work:Lunch`.
private func noteLines(_ context: ModelContext) throws -> [String] {
    try entries(context).map { "\($0.kind.rawValue):\($0.note)" }
}

// MARK: - The timer

@Test func `a block started with a note keeps it as one line, and so does its first work entry`() throws {
    let desk = try Desk()

    try desk.engine.start(desk.acme, note: "  Review the\ncheckout PR\n", at: nine)

    #expect(try desk.engine.runningBlock()?.note == "Review the checkout PR")
    #expect(try noteLines(desk.context) == ["work:Review the checkout PR"])
}

@Test func `a block started with no note looks as before: no note on it or its entries`() throws {
    let desk = try Desk()

    try desk.engine.start(desk.acme, at: nine)
    try desk.engine.startBreak(minutes: 5, at: at(10))
    try desk.engine.endBreak(at: at(12))

    #expect(try desk.engine.runningBlock()?.note == "")
    #expect(try noteLines(desk.context) == ["work:", "break:", "work:"])
}

@Test func `a noted break gives its note to the break entry, and the work after it takes the block's again`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try desk.engine.startBreak(minutes: 15, note: "Coffee\nand a walk", at: at(20))
    #expect(try desk.engine.settle(at: at(21)).state == .onBreak)
    try desk.engine.endBreak(at: at(30))

    #expect(try noteLines(desk.context) == [
        "work:Review the checkout PR", "break:Coffee and a walk", "work:Review the checkout PR",
    ])
    #expect(try entries(desk.context)[1].plannedMinutes == 15)
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a break that ends by itself is followed by work with the block's note`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)
    try desk.engine.startBreak(minutes: 5, note: "Coffee", at: at(10))

    _ = try desk.engine.settle(at: at(20))

    #expect(try noteLines(desk.context) == [
        "work:Review the checkout PR", "break:Coffee", "work:Review the checkout PR",
    ])
}

@Test func `a break taken with no note, as the rhythm, the menu and the hook tool take one, has none`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try desk.engine.startBreak(minutes: 5, at: at(25))

    #expect(try noteLines(desk.context) == ["work:Review the checkout PR", "break:"])
}

@Test func `pausing and resuming starts work again with the block's note`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try desk.engine.pause(at: at(10))
    try desk.engine.resume(at: at(15))
    try desk.engine.end(at: at(30))

    #expect(try noteLines(desk.context) == ["work:Review the checkout PR", "work:Review the checkout PR"])
    #expect(try blocks(desk.context).map(\.note) == ["Review the checkout PR"])
    #expect(try blocks(desk.context).map(\.state) == [.done])
}

@Test func `a new issue after a minute starts work with the block's note, before it keeps the entry`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try desk.engine.start(desk.acme, project: issueDesk.webShop, issue: issue412, note: "Checkout", at: nine)

    // Within a minute the running entry takes the issue itself.
    try desk.engine.changeIssue(to: issue415, at: at(0.5))
    #expect(try noteLines(desk.context) == ["work:Checkout"])

    // After a minute a new entry starts, with the block's note.
    try desk.engine.changeIssue(to: issue412, at: at(10))

    let all = try entries(desk.context)
    #expect(all.map(\.note) == ["Checkout", "Checkout"])
    #expect(all.map { $0.issueLink?.key } == ["ACM-415", "ACM-412"])
}

@Test func `a switch keeps the notes of the block it ends, and the new block has none`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try desk.engine.switchTo(desk.globex, at: at(20))

    let all = try entries(desk.context)
    #expect(all.map { $0.workspace?.name } == ["Acme", "Globex"])
    #expect(all.map(\.note) == ["Review the checkout PR", ""])
    #expect(try blocks(desk.context).map(\.note) == ["Review the checkout PR", ""])
}

@Test func `ending a noted block keeps the note on it and its entries`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)

    try desk.engine.end(at: at(30))

    let (_, restarted) = desk.restarted()
    #expect(try noteLines(restarted) == ["work:Review the checkout PR"])
    #expect(try blocks(restarted).map(\.note) == ["Review the checkout PR"])
}

// MARK: - The plan

@Test func `a planned block started keeps its note, and every work entry of it takes the note`() throws {
    let desk = try Desk()
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, note: "Review the\ncheckout PR", on: mondayMeetings, now: morning,
    )
    #expect(block.note == "Review the checkout PR")

    try desk.engine.start(planned: block, at: monday(11, 5))
    try desk.engine.startBreak(minutes: 5, note: "Coffee", at: monday(11, 20))
    try desk.engine.endBreak(at: monday(11, 23))
    try desk.engine.pause(at: monday(11, 40))
    try desk.engine.resume(at: monday(11, 45))
    try desk.engine.end(at: monday(11, 50))

    #expect(block.note == "Review the checkout PR")
    #expect(try noteLines(desk.context) == [
        "work:Review the checkout PR", "break:Coffee", "work:Review the checkout PR", "work:Review the checkout PR",
    ])
}

@Test func `a planned break started becomes a break with nothing running that carries its note`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60, "Lunch")
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: monday(11))

    let started = try desk.engine.start(plannedBreak: lunch, at: monday(11, 50))

    #expect(started.note == "Lunch")
    #expect(started.start == monday(11, 50))
    #expect(started.end == monday(12, 50))
    #expect(lunch.isStarted)
    #expect(try noteLines(desk.context) == ["work:Review the checkout PR"])
}

@Test func `a planned break with no name starts a break with no note`() throws {
    let desk = try Desk()
    let unnamed = try desk.addBreak(monday(12), 30, "  ")

    #expect(try desk.engine.start(plannedBreak: unnamed, at: monday(12)).note == "")
}

@Test func `the form of a planned block or break opens with its note`() throws {
    let desk = try Desk()
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, note: "Review the checkout PR", on: mondayMeetings, now: morning,
    )
    let lunch = try desk.addBreak(monday(12), 60, "Lunch")
    let plain = try desk.add(desk.globex, monday(15), 30)

    let blockDraft = PlanDraft(block)
    #expect(!blockDraft.isBreak)
    #expect(blockDraft.name == "Review the checkout PR")
    let breakDraft = PlanDraft(lunch)
    #expect(breakDraft.isBreak)
    #expect(breakDraft.name == "Lunch")
    #expect(PlanDraft(plain).name == "")
    #expect(PlannedBlockDraft(block)?.note == "Review the checkout PR")
    #expect(PlannedBlockDraft(plain)?.note == "")
}

@Test func `adding a block or a break from the form saves the draft's note as one line`() throws {
    let desk = try Desk()
    let draft = PlanDraft(
        isBreak: false, start: monday(11), minutes: 60, workspace: desk.acme, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: " Review the\ncheckout PR ",
    )
    let breakDraft = PlanDraft(
        isBreak: true, start: monday(12), minutes: 30, workspace: nil, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: "Lunch\n",
    )

    let added = try desk.planner.add(draft, on: mondayMeetings, now: morning)
    let addedBreak = try desk.planner.add(breakDraft, on: mondayMeetings, now: morning)

    guard case let .block(block) = added, case let .plannedBreak(lunch) = addedBreak else {
        Testing.Issue.record("added \(added) and \(addedBreak)")
        return
    }
    #expect(block.note == "Review the checkout PR")
    #expect(lunch.note == "Lunch")
    #expect(PlanDraft(block).name == "Review the checkout PR")
}

@Test func `changing a planned block saves its new note as one line, and an emptied note removes it`() throws {
    let desk = try Desk()
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, note: "Review the checkout PR", on: mondayMeetings, now: morning,
    )

    var draft = try #require(PlannedBlockDraft(block))
    draft.note = "Write the\nrelease notes "
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    #expect(block.note == "Write the release notes")
    #expect(blockLine(block) == "Acme 11:00+60")

    draft.note = "  "
    try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning)
    #expect(block.note == "")
}

@Test func `a refused change leaves the planned block's note as it was`() throws {
    let desk = try Desk()
    let block = try desk.planner.add(
        desk.acme, at: monday(11), minutes: 60, note: "Review the checkout PR", on: mondayMeetings, now: morning,
    )

    var draft = try #require(PlannedBlockDraft(block))
    draft.note = "Another note"
    draft.minutes = 0
    #expect(throws: (any Error).self) { try desk.planner.change(block, to: draft, on: mondayMeetings, now: morning) }

    #expect(block.note == "Review the checkout PR")
}

// MARK: - The entry sheet

@Test func `an entry added by hand keeps its note as one line`() throws {
    let desk = try Desk()

    let entry = try EntryEditor(context: desk.context).add(
        EntryDraft(start: at(-60), end: at(-30), workspace: desk.acme, kind: .break, note: "Walk\nthe dog "),
        at: nine,
    )

    #expect(entry.note == "Walk the dog")
    #expect(entry.kind == .break)
}

@Test func `a changed note is saved as one line, and one left as it was stays as it is, over lines too`() throws {
    let desk = try Desk()
    let editor = EntryEditor(context: desk.context)
    let note = "Checkout, \"the redirect\" again\nthen the notes"
    let entry = try insert(desk.context, desk.acme, at(-60), at(-30), note: note)

    // Moved, its note left as it was.
    var draft = EntryDraft(entry, now: nine)
    draft.start = at(-90)
    try editor.update(entry, to: draft, at: nine)
    #expect(entry.start == at(-90))
    #expect(entry.note == note)

    draft = EntryDraft(entry, now: nine)
    draft.note = "Release\nchecklist "
    try editor.update(entry, to: draft, at: nine)
    #expect(entry.note == "Release checklist")
}

@Test func `the running block's entry takes a changed note as one line, and keeps one left as it was`() throws {
    let desk = try Desk()
    let editor = EntryEditor(context: desk.context)
    try desk.engine.start(desk.acme, note: "Review the checkout PR", at: nine)
    let running = try #require(try entries(desk.context).first)
    running.note = "Two\nlines"
    try desk.context.save()

    var draft = EntryDraft(running, now: at(10))
    try editor.update(running, to: draft, at: at(10))
    #expect(running.note == "Two\nlines")

    draft.note = "Pair on\nthe import"
    try editor.update(running, to: draft, at: at(10))
    #expect(running.note == "Pair on the import")
    #expect(try desk.engine.runningBlock()?.note == "Review the checkout PR")
}
