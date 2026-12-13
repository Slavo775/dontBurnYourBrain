@testable import DontBurnCore
import Foundation
import Testing

// Card #179, round 3: the comment field writes its text back as the focus
// comes and goes, with no key pressed. Keeping the notes a row offers keeps
// no comment of his, so the row goes on following its entries' notes, and
// every key he types still reaches the store.

@Test func `the offered notes written back with no key keep no comment, and the row follows a later note`() throws {
    let desk = try ReviewDesk()
    let entry = try desk.entry(0, 60, on: issue412, note: "Note two")
    try desk.entry(60, 70, on: issue415, note: "Currency fix")
    try desk.entry(70, 80, on: issue415, note: "Rates table")
    let row = try desk.row("ACM-412")
    let joined = try desk.row("ACM-415")
    #expect(row.comment == "Note two")
    #expect(joined.comment == "Currency fix; Rates table")

    try row.keep(comment: row.comment, in: desk.context)
    try joined.keep(comment: joined.comment, in: desk.context)

    #expect(try storedChanges(desk) == ["- ", "- "])
    entry.note = "Note three"
    try desk.context.save()
    #expect(try desk.row("ACM-412").comment == "Note three")
    #expect(try desk.row("ACM-415").comment == "Currency fix; Rates table")
}

@Test func `typing the notes over his own comment keeps none, and the row follows a later note`() throws {
    let desk = try ReviewDesk()
    let entry = try desk.entry(0, 60, on: issue412, note: "Note two")
    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)
    #expect(try storedChanges(desk) == ["- Checkout fixed"])

    try desk.row("ACM-412").keep(comment: "Note two", in: desk.context)

    #expect(try storedChanges(desk) == ["- "])
    entry.note = "Note three"
    try desk.context.save()
    #expect(try desk.row("ACM-412").comment == "Note three")
}

@Test(arguments: [false, true])
func `every key he types lands, also on a row read before the keys before it`(readsAgain: Bool) throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Note two")
    let first = try desk.row("ACM-412")

    for (typed, kept) in [("Note twox", "Note twox"), ("Note two", ""), ("Note tw", "Note tw"), ("", "")] {
        try (readsAgain ? desk.row("ACM-412") : first).keep(comment: typed, in: desk.context)

        #expect(try storedChanges(desk) == ["- \(kept)"])
        #expect(try desk.row("ACM-412").comment == (typed.isEmpty ? "Note two" : typed))
    }
}

@Test func `on a row whose only push is a failed send, the notes written back keep no comment`() throws {
    let desk = try ReviewDesk()
    let entry = try desk.entry(0, 60, on: issue412, note: "Note two")
    try desk.sentPush("ACM-412", id: nil, minutes: 0).failure = .unreachable
    try desk.context.save()
    let row = try desk.row("ACM-412")

    try row.keep(comment: row.comment, in: desk.context)

    #expect(try storedChanges(desk) == ["- "])
    entry.note = "Note three"
    try desk.context.save()
    #expect(try desk.row("ACM-412").comment == "Note three")
}

@MainActor
@Test func `a row whose notes were only written back sends the notes it shows when sent`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    let entry = try desk.entry(0, 60, on: issue412, note: "Note two")
    let row = try desk.row("ACM-412")
    try row.keep(comment: row.comment, in: desk.context)
    entry.note = "Note three"
    try desk.context.save()

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.comment) == ["Note three"])
    #expect(try desk.push("ACM-412").sentComment == "Note three")
    #expect(try await tracker.kept("30001", on: "ACM-412")?.comment == "Note three")
    #expect(try storedChanges(desk) == ["- Note three"])
}

@MainActor
@Test(arguments: [false, true])
func `a row that holds a worklog, or may, keeps its comment as written back, and an emptied one stays empty`(
    isUnknown: Bool,
) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    let entry = try desk.entry(0, 60, on: issue412, note: "Note two")
    if isUnknown {
        tracker.loseAnswer(toAdd: "ACM-412")
    }
    try await desk.sendDay(through: tracker)
    #expect(try desk.push("ACM-412").isOutcomeUnknown == isUnknown)
    #expect(try desk.push("ACM-412").sentComment == "Note two")
    let states = try stateLines(desk.review())
    #expect(isUnknown || states == ["ACM-412 sent -"])
    let row = try desk.row("ACM-412")

    try row.keep(comment: row.comment, in: desk.context)

    #expect(try storedChanges(desk) == ["- Note two"])
    #expect(try stateLines(desk.review()) == states)
    entry.note = "Note three"
    try desk.context.save()
    #expect(try desk.row("ACM-412").comment == "Note two")
    #expect(try stateLines(desk.review()) == states)

    try desk.row("ACM-412").keep(comment: "", in: desk.context)

    #expect(try storedChanges(desk) == ["- "])
    #expect(try desk.row("ACM-412").comment == "")
}
