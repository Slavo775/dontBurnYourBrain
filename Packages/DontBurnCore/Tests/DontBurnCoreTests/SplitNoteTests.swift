@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #195: time away and a meeting taken split a running work entry, and the
// work part after the split continues that entry, so it keeps the entry's own
// note: as the block gave it, edited, or emptied, never the block's instead.
// Only a start, a resume or a switch copies the block's note. Acme's block
// runs from nine, and the split covers 20 to 40 minutes after nine.

/// The running entry's note before a split, and the note the work part after it has.
struct SplitNote: Sendable, CustomTestStringConvertible {
    /// The block's note, which its first work entry starts with.
    let block: String
    /// The note the running entry is changed to through the entry sheet, or `nil` when left as it was.
    let edited: String?
    /// The note of both work parts once it is split.
    let kept: String

    var testDescription: String {
        "block '\(block)', entry \(edited.map { "edited to '\($0)'" } ?? "as it was")"
    }
}

/// The owner's table at intake.
let splitNotes = [
    SplitNote(block: "Checkout", edited: nil, kept: "Checkout"),
    SplitNote(block: "Checkout", edited: "Payment step", kept: "Payment step"),
    SplitNote(block: "Checkout", edited: "", kept: ""),
    SplitNote(block: "", edited: nil, kept: ""),
]

/// One way a running work entry is split from 20 to 40 minutes after nine.
enum NoteSplit: CaseIterable, Sendable {
    /// Time away with no calendar connected, so no meeting is named, answered Break, Meeting or Discard.
    case awayBreak, awayMeeting, awayDiscard
    /// Time away answered Meeting, naming the calendar's meeting during it.
    case awayCalendarMeeting
    /// The calendar's meeting taken, as the panel's question and Today take it.
    case meetingTaken

    /// The entries this split leaves when the work keeps `note`, as `kind 'note'`.
    func lines(keeping note: String) -> [String] {
        let work = "work '\(note)'"
        return switch self {
        case .awayBreak: [work, "break ''", work]
        case .awayMeeting: [work, "meeting ''", work]
        case .awayDiscard: [work, work]
        case .awayCalendarMeeting, .meetingTaken: [work, "meeting 'Design review'", work]
        }
    }

    /// Splits the running entry on `desk` as the app does.
    func split(_ desk: Desk) throws {
        let review = meetingEvent(20, 40)
        if self == .meetingTaken {
            try desk.engine.take(review, in: desk.acme.id, at: at(50))
            return
        }
        let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)
        switch self {
        case .awayBreak: try desk.engine.settle(away, as: .break, at: at(41))
        case .awayMeeting: try desk.engine.settle(away, as: .meeting, at: at(41))
        case .awayDiscard: try desk.engine.settle(away, as: .discard, at: at(41))
        case .awayCalendarMeeting, .meetingTaken:
            let named = try #require(try desk.engine.meeting(during: away, in: dayOfNine([review])))
            try desk.engine.settle(away, as: .meeting, meeting: named, in: desk.acme.id, at: at(41))
        }
    }
}

/// The entries, earliest first, as `kind 'note'`.
private func noteLines(_ context: ModelContext) throws -> [String] {
    try entries(context).map { "\($0.kind) '\($0.note)'" }
}

/// A desk whose Acme block, started at nine with the note `note`, runs for two
/// hours, and whose running entry's note is changed to `edited` at ten past
/// through the entry sheet, when it is not `nil`.
private func runningWithNote(_ note: String, edited: String?) throws -> Desk {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, note: note, at: nine)
    if let edited {
        let running = try #require(try entries(desk.context).first)
        var draft = EntryDraft(running, now: at(10))
        draft.note = edited
        try EntryEditor(context: desk.context).update(running, to: draft, at: at(10))
    }
    return desk
}

@Test(arguments: NoteSplit.allCases, splitNotes)
func `the work after a split keeps the split entry's note, edited, emptied or as the block gave it`(
    split: NoteSplit, note: SplitNote,
) throws {
    let desk = try runningWithNote(note.block, edited: note.edited)

    try split.split(desk)

    #expect(try noteLines(desk.context) == split.lines(keeping: note.kept))
    #expect(try entries(desk.context).last?.end == nil)
    #expect(try desk.engine.runningBlock()?.note == note.block)
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: [NoteSplit.awayBreak, .awayMeeting, .awayDiscard])
func `with no calendar connected, the time away names no meeting and its split still keeps the entry's note`(
    split: NoteSplit,
) throws {
    let desk = try runningWithNote("Checkout", edited: "Payment step")
    #expect(try desk.engine.meeting(during: away(20, 40), in: nil) == nil)

    try split.split(desk)

    #expect(try noteLines(desk.context) == split.lines(keeping: "Payment step"))
    #expect(try entries(desk.context).allSatisfy { $0.calendarEventKey == nil && $0.source == .timer })
}

@Test func `a resume, a break's end, a new issue and a switch after an edited entry take the block's note`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try desk.engine.start(
        desk.acme, minutes: 120, project: issueDesk.webShop, issue: issue412, rhythm: .none, note: "Checkout", at: nine,
    )
    let editor = EntryEditor(context: desk.context)
    var started: [String] = []
    // Notes the running entry as it started, then edits it at `minutes` after nine.
    func startedThenEdited(at minutes: Double) throws {
        let running = try #require(try entries(desk.context).last)
        started.append(running.note)
        var draft = EntryDraft(running, now: at(minutes))
        draft.note = "Payment step"
        try editor.update(running, to: draft, at: at(minutes))
    }

    try startedThenEdited(at: 5)
    try desk.engine.pause(at: at(10))
    try desk.engine.resume(at: at(15))
    try startedThenEdited(at: 20)
    try desk.engine.startBreak(minutes: 5, at: at(25))
    try desk.engine.endBreak(at: at(28))
    try startedThenEdited(at: 35)
    try desk.engine.changeIssue(to: issue415, at: at(40))
    try startedThenEdited(at: 45)
    try desk.engine.switchTo(desk.globex, at: at(50))
    let switched = try #require(try entries(desk.context).last)
    started.append(switched.note)

    // The Globex block was started with no note.
    #expect(started == ["Checkout", "Checkout", "Checkout", "Checkout", ""])
    #expect(try noteLines(desk.context) == [
        "work 'Payment step'", "work 'Payment step'", "break ''", "work 'Payment step'", "work 'Payment step'",
        "work ''",
    ])
}
