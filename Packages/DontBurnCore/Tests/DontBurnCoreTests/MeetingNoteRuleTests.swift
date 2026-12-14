@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #205: every meeting entry has a note, the calendar's title or what he
// typed in its place, saved as one line. One that is blank once saved is
// refused by `take`, by the answer Meeting about time away and by the entry
// sheet, on add and on update, an old meeting entry with no note included.

// MARK: - What counts as a note

@Test(arguments: ["", " ", "   ", "\n", "\r\n", " \n\t \n"])
func `text that is empty once saved, white space and line breaks only, is no meeting note`(text: String) {
    #expect(!text.isMeetingNote)
}

@Test(arguments: ["Acme weekly", " Acme weekly\n", "a", "Sprint\nplanning"])
func `text with anything left once saved is a meeting note`(text: String) {
    #expect(text.isMeetingNote)
}

// MARK: - Taking a meeting

@Test(arguments: ["", "  ", "\n \n"])
func `a blank note is refused before anything changes, and the meeting stays offered`(note: String) throws {
    let issues = try IssueDesk()
    try issues.startWebShop(minutes: 0)
    let review = meetingEvent(20, 40)
    let before = try entryLines(issues.context)

    #expect(throws: MeetingEntryError.blankNote) {
        try issues.engine.take(review, in: issues.desk.acme.id, note: note, at: at(50))
    }

    #expect(try entryLines(issues.context) == before)
    #expect(try !issues.engine.isTaken(review))
}

@Test func `a blank calendar title with no note typed is refused too`() throws {
    let desk = try Desk()
    let untitled = meetingEvent(20, 40, title: " \n", key: "untitled")

    #expect(throws: MeetingEntryError.blankNote) {
        try desk.engine.take(untitled, in: desk.acme.id, at: at(50))
    }
    #expect(try entries(desk.context).isEmpty)
}

@Test func `an edited note reaches every meeting piece as one line, and the work around keeps its own note`() throws {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 60, project: issues.webShop, issue: issue412, rhythm: .none,
        note: "Checkout fix", at: at(30),
    )
    let review = meetingEvent(20, 50, title: "Acme weekly")

    try issues.engine.take(review, in: issues.desk.acme.id, note: "  Weekly\nsync ", at: at(60))

    #expect(try pieces(issues.context) == [meeting(20, 30), meeting(30, 50), work(50, nil)])
    #expect(try entries(issues.context).map(\.note) == ["Weekly sync", "Weekly sync", "Checkout fix"])
    #expect(try entries(carrying: review, in: issues.context).map(\.calendarEventKey) == [review.key, review.key])
}

@Test func `with no note typed every meeting piece takes the calendar's title`() throws {
    let issues = try IssueDesk()
    try issues.startWebShop(minutes: 30)
    let review = meetingEvent(20, 50, title: "Acme weekly")

    try issues.engine.take(review, in: issues.desk.acme.id, at: at(60))

    #expect(try entries(carrying: review, in: issues.context).map(\.note) == ["Acme weekly", "Acme weekly"])
}

// MARK: - The answer Meeting about time away

@Test func `the answer Meeting about time away refuses a blank note, changing nothing, and keeps a typed one`(
) throws {
    let desk = try acmeBlock()
    let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)
    let review = meetingEvent(20, 40, title: "Acme weekly")
    let before = try pieces(desk.context)

    #expect(throws: MeetingEntryError.blankNote) {
        try desk.engine.settle(away, as: .meeting, meeting: review, in: desk.acme.id, note: " \n", at: at(41))
    }
    #expect(try pieces(desk.context) == before)

    try desk.engine.settle(away, as: .meeting, meeting: review, in: desk.acme.id, note: " Weekly\nsync", at: at(41))
    #expect(try entries(carrying: review, in: desk.context).map(\.note) == ["Weekly sync"])
}

@Test func `the answer Break about time away needs no note, even with a meeting whose title is blank`() throws {
    let desk = try acmeBlock()
    let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)

    try desk.engine.settle(away, as: .break, meeting: meetingEvent(20, 40, title: " "), in: desk.acme.id, at: at(41))

    #expect(try pieces(desk.context) == [work(0, 20), breakPiece(20, 40), work(40, nil)])
}

// MARK: - The entry sheet

@Test(arguments: ["", " ", "\n"])
func `the entry sheet refuses to add a meeting with a blank note, and adds nothing`(note: String) throws {
    let desk = try Desk()
    let draft = EntryDraft(start: at(-60), end: at(-30), workspace: desk.acme, kind: .meeting, note: note)

    #expect(throws: EntryChangeError.meetingWithoutNote) {
        try EntryEditor(context: desk.context).add(draft, at: nine)
    }
    #expect(try entries(desk.context).isEmpty)
}

@Test func `the entry sheet adds a meeting with a note as one line, and work with no note as before`() throws {
    let desk = try Desk()
    let editor = EntryEditor(context: desk.context)

    try editor.add(
        EntryDraft(start: at(-60), end: at(-30), workspace: desk.acme, kind: .meeting, note: " Acme\nweekly "),
        at: nine,
    )
    try editor.add(EntryDraft(start: at(-30), end: at(-10), workspace: desk.acme, kind: .work, note: " "), at: nine)

    #expect(try entries(desk.context).map(\.note) == ["Acme weekly", ""])
}

@Test func `the note is checked last, so an overlap or the future is named first`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.globex, at(-50), at(-40))
    let editor = EntryEditor(context: desk.context)

    #expect(throws: EntryChangeError.overlaps(start: at(-50), end: at(-40))) {
        try editor.add(EntryDraft(start: at(-60), end: at(-30), workspace: desk.acme, kind: .meeting), at: nine)
    }
    #expect(throws: EntryChangeError.inFuture) {
        try editor.add(EntryDraft(start: at(-20), end: at(10), workspace: desk.acme, kind: .meeting), at: nine)
    }
}

@Test func `an old meeting entry with no note is saved only once it has one`() throws {
    let desk = try Desk()
    let old = try insert(desk.context, desk.globex, at(-90), at(-30), kind: .meeting, source: .calendar)
    let editor = EntryEditor(context: desk.context)
    var draft = EntryDraft(old, now: nine)
    draft.end = at(-40)

    #expect(throws: EntryChangeError.meetingWithoutNote) { try editor.update(old, to: draft, at: nine) }
    #expect(try entries(desk.restarted().context).map(\.end) == [at(-30)])

    draft.note = "Globex planning"
    try editor.update(old, to: draft, at: nine)
    #expect(try entries(desk.restarted().context).map { "\($0.note) \($0.end == at(-40))" } == ["Globex planning true"])
}

@Test func `the entry sheet refuses to empty a meeting's note, and keeps the note it had`() throws {
    let desk = try Desk()
    let weekly = try insert(
        desk.context, desk.acme, at(-90), at(-30), kind: .meeting, note: "Acme weekly", source: .calendar,
    )
    var draft = EntryDraft(weekly, now: nine)
    draft.note = "  \n"

    #expect(throws: EntryChangeError.meetingWithoutNote) {
        try EntryEditor(context: desk.context).update(weekly, to: draft, at: nine)
    }
    #expect(try entries(desk.restarted().context).map(\.note) == ["Acme weekly"])
}

@Test func `a meeting in the running block takes a new note, and refuses a blank one`() throws {
    let issues = try IssueDesk()
    try issues.startWebShop(minutes: 0)
    let review = meetingEvent(20, 40, title: "Acme weekly")
    try issues.engine.take(review, in: issues.desk.acme.id, at: at(50))
    let part = try #require(try entries(carrying: review, in: issues.context).first)
    #expect(EntryEditor.isNoteOnly(part))
    let editor = EntryEditor(context: issues.context)
    var draft = EntryDraft(part, now: at(55))

    draft.note = " "
    #expect(throws: EntryChangeError.meetingWithoutNote) { try editor.update(part, to: draft, at: at(55)) }
    #expect(part.note == "Acme weekly")

    draft.note = "Weekly sync"
    try editor.update(part, to: draft, at: at(55))
    #expect(try entries(carrying: review, in: issues.context).map(\.note) == ["Weekly sync"])
}
