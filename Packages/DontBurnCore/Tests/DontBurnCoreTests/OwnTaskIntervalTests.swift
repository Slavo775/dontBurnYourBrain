@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210: a task's intervals are added, edited, split and deleted with
// Today's entry sheet. A new one is work in the task's project and
// workspace, the Length row moves the end, and an entry that names a task
// cannot move to another workspace while it names it.

// MARK: - Adding an interval

@Test func `an interval added on a task is work in the task's project and workspace, whatever the draft says`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let nightly = try desk.task("Nightly import", in: desk.dataPlatform)
    let draft = EntryDraft(
        start: at(-60), end: at(-30), workspace: desk.issues.desk.personal, kind: .meeting,
        note: "  Read the logs  ", issue: issue412,
    )
    let editor = EntryEditor(context: desk.context)

    let added = try editor.add(draft, on: footer, at: nine)
    let onGlobex = try editor.add(EntryDraft(start: at(-90), end: at(-60), workspace: nil), on: nightly, at: nine)

    #expect(added.workspace === desk.issues.desk.acme)
    #expect(added.project === desk.webShop)
    #expect(added.kind == .work)
    #expect(added.source == .manual)
    #expect(added.note == "Read the logs")
    #expect(added.issueLink?.issue == footer.issue)
    #expect(added.issueLink?.trackerAccount == nil)
    #expect(onGlobex.workspace === desk.issues.desk.globex)
    #expect(onGlobex.project === desk.dataPlatform)
    #expect(try desk.intervals(of: footer).items.map(\.entry) == [added])
}

@Test func `an interval is refused for a project whose time is not tracked or that stopped using own tasks`() throws {
    let desk = try TaskDesk()
    desk.issues.reading.usesOwnTasks = true
    let notes = try desk.task("Read the notes", in: desk.issues.reading)
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    desk.webShop.usesOwnTasks = false
    let editor = EntryEditor(context: desk.context)
    let draft = EntryDraft(start: at(-60), end: at(-30), workspace: nil)

    #expect(throws: ProjectAssignmentError.notTimeTracked) { try editor.add(draft, on: notes, at: nine) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try editor.add(draft, on: footer, at: nine) }
    #expect(try entries(desk.context).isEmpty)
}

@Test func `an interval is refused as any entry is, and a task with no project has no workspace`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let editor = EntryEditor(context: desk.context)
    try editor.add(EntryDraft(start: at(-60), end: at(-30), workspace: nil), on: footer, at: nine)

    #expect(throws: EntryChangeError.overlaps(start: at(-60), end: at(-30))) {
        try editor.add(EntryDraft(start: at(-45), end: at(-15), workspace: nil), on: footer, at: nine)
    }
    #expect(throws: EntryChangeError.inFuture) {
        try editor.add(EntryDraft(start: at(-15), end: at(15), workspace: nil), on: footer, at: nine)
    }
    #expect(throws: EntryChangeError.endNotAfterStart) {
        try editor.add(EntryDraft(start: at(-15), end: at(-15), workspace: nil), on: footer, at: nine)
    }
    footer.project = nil
    #expect(throws: EntryChangeError.noWorkspace) {
        try editor.add(EntryDraft(start: at(-15), end: at(-5), workspace: nil), on: footer, at: nine)
    }
    #expect(try entries(desk.context).count == 1)
}

// MARK: - The Length row

@Test func `the draft's length is its whole minutes, and setting it moves the end and keeps the start`() {
    var draft = EntryDraft(start: at(0), end: at(90).addingTimeInterval(30), workspace: nil)
    #expect(draft.length == 90 * 60)

    draft.length = 30 * 60
    #expect(draft.start == at(0))
    #expect(draft.end == at(30))

    draft.length = -600
    #expect(draft.end == at(0))
    #expect(draft.length == 0)

    draft.end = at(-10)
    #expect(draft.length == 0)
}

// MARK: - A task stays in its project

@Test func `an entry that names a task cannot move to another workspace, and changes nothing when refused`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let entry = try desk.entry(on: footer, at(-60), at(-30))
    var moved = EntryDraft(entry, now: nine)
    moved.workspace = desk.issues.desk.globex
    moved.note = "Moved"

    #expect(throws: EntryChangeError.taskStaysInProject) {
        try EntryEditor(context: desk.context).update(entry, to: moved, at: nine)
    }

    #expect(entry.workspace === desk.issues.desk.acme)
    #expect(entry.project === desk.webShop)
    #expect(entry.note.isEmpty)
    #expect(entry.issueLink?.issue == footer.issue)
}

@Test func `an entry that takes its task off may move, and one that stays in its workspace keeps its task`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let staying = try desk.entry(on: footer, at(-90), at(-60))
    let leaving = try desk.entry(on: footer, at(-60), at(-30))
    let editor = EntryEditor(context: desk.context)
    var note = EntryDraft(staying, now: nine)
    note.note = "Checked the logs"
    var move = EntryDraft(leaving, now: nine)
    move.workspace = desk.issues.desk.globex
    move.issue = nil

    try editor.update(staying, to: note, at: nine)
    try editor.update(leaving, to: move, at: nine)

    #expect(staying.note == "Checked the logs")
    #expect(staying.issueLink?.issue == footer.issue)
    #expect(leaving.workspace === desk.issues.desk.globex)
    #expect(leaving.project == nil)
    #expect(leaving.issueLink == nil)
}

// MARK: - Editing, splitting and deleting an interval

@Test func `an interval edited keeps its task, split gives two of the task, and deleted leaves the others`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let editor = EntryEditor(context: desk.context)
    let interval = try editor.add(EntryDraft(start: at(-120), end: at(-60), workspace: nil), on: footer, at: nine)

    var edited = EntryDraft(interval, now: nine)
    edited.length = 90 * 60
    edited.note = "Read the cron output"
    try editor.update(interval, to: edited, at: nine)
    #expect(interval.end == at(-30))
    #expect(try desk.intervals(of: footer).time.total == 90 * 60)

    let second = try editor.split(interval, at: at(-60), now: nine, calendar: prague)
    let split = try desk.intervals(of: footer)
    #expect(split.items.map(\.entry) == [second, interval])
    #expect(split.items.map(\.entry.note) == ["Read the cron output", "Read the cron output"])
    #expect(split.time.total == 90 * 60)
    #expect(try ownTaskLinks(desk.issues.desk.container).count == 2)

    try editor.delete(second, at: nine)
    let left = try desk.intervals(of: footer)
    #expect(left.items.map(\.entry) == [interval])
    #expect(left.time.total == 60 * 60)
    #expect(try ownTaskLinks(desk.issues.desk.container).count == 1)
}
