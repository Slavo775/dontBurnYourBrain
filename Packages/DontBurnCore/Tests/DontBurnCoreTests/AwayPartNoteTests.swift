@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #202: an answer of Break or Meeting gives the away part the same note
// wherever the time away falls in the work entry: none, or the title of the
// meeting named. Never the work's note, also when the time away begins at the
// work entry's own start, as after a break ran out while he was away, so the
// work entry itself becomes the away part. The work after the return keeps
// the entry's note, as card #195 settled. Acme's block runs from nine with the
// note "Checkout", and a named meeting is the calendar's from 15 to 40 minutes after nine.

/// An answer to the question about time away, the meeting it names, and the away part it leaves.
struct AwayNoteAnswer: Sendable, CustomTestStringConvertible {
    let answer: AwayAnswer
    /// The title of the calendar's meeting the question names, or `nil` with none named.
    let named: String?
    /// The away part as `kind 'note'`.
    let part: String

    var testDescription: String {
        "\(answer), \(named.map { "'\($0)' named" } ?? "no meeting named")"
    }
}

/// Break and Meeting, each with no meeting named and with one named.
let awayNoteAnswers = [
    AwayNoteAnswer(answer: .break, named: nil, part: "break ''"),
    AwayNoteAnswer(answer: .break, named: "Acme design review", part: "break ''"),
    AwayNoteAnswer(answer: .meeting, named: nil, part: "meeting ''"),
    AwayNoteAnswer(answer: .meeting, named: "Acme design review", part: "meeting 'Acme design review'"),
]

/// Where the time away begins in the running work entry.
enum AwayStart: CaseIterable, Sendable {
    /// At the entry's start: a five-minute break from ten ran out at 15 while
    /// he was away, work went on, and he came back at 40.
    case entryStart
    /// Later in the entry: he left at 20 and came back at 40.
    case later

    /// Asks about the time away on `desk`, as the app does on his return.
    func asked(on desk: Desk) throws -> TimeAway {
        switch self {
        case .entryStart:
            try desk.engine.startBreak(minutes: 5, at: at(10))
            return try askedAway(desk, since: 10, returnedAt: 40, by: .idle)
        case .later:
            return try askedAway(desk, since: 20, returnedAt: 40, by: .idle)
        }
    }

    /// The entries before the time away, as `kind 'note'`.
    var before: [String] {
        switch self {
        case .entryStart: ["work 'Checkout'", "break ''"]
        case .later: ["work 'Checkout'"]
        }
    }
}

/// A desk whose Acme runs a block of `minutes` from nine with the note "Checkout", with no rhythm.
private func checkoutBlock(minutes: Int = 120) throws -> Desk {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: minutes, rhythm: .none, note: "Checkout", at: nine)
    return desk
}

/// The entries, earliest first, as `kind 'note'`.
private func noteLines(_ context: ModelContext) throws -> [String] {
    try entries(context).map { "\($0.kind) '\($0.note)'" }
}

/// Gives `answer` about `away` on `desk` a minute after the return, naming
/// the calendar's meeting when it names one, as the panel does.
private func settle(_ away: TimeAway, as answer: AwayNoteAnswer, on desk: Desk) throws {
    let now = away.end.addingTimeInterval(60)
    guard let title = answer.named else {
        try desk.engine.settle(away, as: answer.answer, at: now)
        return
    }
    let day = dayOfNine([meetingEvent(15, 40, title: title)])
    let named = try #require(try desk.engine.meeting(during: away, in: day))
    try desk.engine.settle(away, as: answer.answer, meeting: named, in: desk.acme.id, at: now)
}

@Test(arguments: awayNoteAnswers, AwayStart.allCases)
func `an answer of Break or Meeting gives the away part the same note at the work entry's start as later in it`(
    answer: AwayNoteAnswer, start: AwayStart,
) throws {
    let desk = try checkoutBlock()
    let away = try start.asked(on: desk)
    let working = try #require(try entries(desk.context).last)

    try settle(away, as: answer, on: desk)

    #expect(try noteLines(desk.context) == start.before + [answer.part, "work 'Checkout'"])
    // At the entry's start the work entry itself is the away part. Later it stays the work before.
    let part = try #require(try entries(desk.context).first { $0.start == away.start })
    #expect((part.persistentModelID == working.persistentModelID) == (start == .entryStart))
    #expect(try entries(desk.context).last?.end == nil)
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: awayNoteAnswers)
func `when the block ran out while he was away, the away part that is the work entry has no work's note`(
    answer: AwayNoteAnswer,
) throws {
    let desk = try checkoutBlock(minutes: 30)
    try desk.engine.startBreak(minutes: 5, at: at(20))
    let away = try askedAway(desk, since: 20, returnedAt: 60, by: .idle)
    let working = try #require(try entries(desk.context).last)

    try settle(away, as: answer, on: desk)

    // The work from 25 is all time away up to the block's end at 30, so no work follows it.
    #expect(away == TimeAway(start: at(25), end: at(60)))
    #expect(try noteLines(desk.context) == ["work 'Checkout'", "break ''", answer.part])
    #expect(try entries(desk.context).last?.persistentModelID == working.persistentModelID)
    #expect(try entries(desk.context).last?.end == at(30))
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: awayNoteAnswers)
func `at the work entry's start the away part has no note, and the work after keeps the edited note`(
    answer: AwayNoteAnswer,
) throws {
    let desk = try checkoutBlock()
    let away = try AwayStart.entryStart.asked(on: desk)
    // He edits the running entry's note while the question waits.
    let running = try #require(try entries(desk.context).last)
    var draft = EntryDraft(running, now: at(40.5))
    draft.note = "Payment step"
    try EntryEditor(context: desk.context).update(running, to: draft, at: at(40.5))

    try settle(away, as: answer, on: desk)

    #expect(try noteLines(desk.context) == ["work 'Checkout'", "break ''", answer.part, "work 'Payment step'"])
    #expect(try desk.engine.runningBlock()?.note == "Checkout")
}

@Test func `a discard at the work entry's start makes no away part, and the work entry keeps its note`() throws {
    let desk = try checkoutBlock()
    let away = try AwayStart.entryStart.asked(on: desk)
    let working = try #require(try entries(desk.context).last)

    try desk.engine.settle(away, as: .discard, at: at(41))

    #expect(try noteLines(desk.context) == ["work 'Checkout'", "break ''", "work 'Checkout'"])
    let last = try #require(try entries(desk.context).last)
    #expect(last.persistentModelID == working.persistentModelID)
    #expect(last.start == at(40))
    #expect(last.end == nil)
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: [AwayAnswer.break, .meeting], AwayStart.allCases)
func `with no calendar connected, the time away names no meeting and its away part has no note`(
    answer: AwayAnswer, start: AwayStart,
) throws {
    let desk = try checkoutBlock()
    let away = try start.asked(on: desk)
    #expect(try desk.engine.meeting(during: away, in: nil) == nil)

    try desk.engine.settle(away, as: answer, at: at(41))

    #expect(try noteLines(desk.context) == start.before + ["\(answer) ''", "work 'Checkout'"])
    #expect(try entries(desk.context).allSatisfy { $0.calendarEventKey == nil && $0.source == .timer })
}
