@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #177: a row that holds no worklog and no comment of his offers its
// work entries' notes as the comment, each once, in the order of their
// starts. What sending sends is kept as his own comment, so a later note
// never turns a sent row changed.

extension ReviewDesk {
    /// A finished Web shop entry from `start` to `end` minutes after nine, of
    /// `kind`, naming `issue`, with `note`.
    @discardableResult
    func entry(
        _ start: Double, _ end: Double, on issue: DontBurnCore.Issue?, kind: TimeEntryKind = .work, note: String,
    ) throws -> TimeEntry {
        let entry = try entry(start, end, on: issue, kind: kind)
        entry.note = note
        try context.save()
        return entry
    }
}

@Test func `a row offers its work entries' notes, each once, by their starts, joined by semicolons`() throws {
    let desk = try ReviewDesk()
    try desk.entry(60, 90, on: issue412, note: "Fix the cart total")
    try desk.entry(0, 30, on: issue412, note: "Review the checkout PR")
    try desk.entry(30, 40, on: issue412, note: "")
    try desk.entry(90, 100, on: issue412, note: "Review the checkout PR")
    try desk.entry(100, 110, on: issue412, note: "  Review the checkout\nPR ")
    try desk.entry(110, 120, on: issue415, note: "Currency fix")

    #expect(try desk.row("ACM-412").comment == "Review the checkout PR; Fix the cart total")
    #expect(try desk.row("ACM-415").comment == "Currency fix")
}

@Test func `breaks and meetings give no notes to the offered comment`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412, note: "Review the checkout PR")
    try desk.entry(30, 45, on: issue412, kind: .break, note: "Coffee")
    try desk.entry(45, 75, on: issue412, kind: .meeting, note: "Acme design review")

    let row = try desk.row("ACM-412")
    #expect(row.comment == "Review the checkout PR")
    #expect(row.time.breaks == wholeMinutes(15))
}

@Test func `a row whose entries have no notes offers no comment, as before`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412)
    try desk.entry(30, 45, on: issue412, kind: .break, note: "Coffee")

    #expect(try desk.row("ACM-412").comment == "")
}

@Test func `the offered comment is cut to the tracker's limit, whole characters only`() throws {
    let desk = try ReviewDesk()
    let long = String(repeating: "a", count: TimeReview.commentLimit - 1)
    try desk.entry(0, 30, on: issue412, note: long)
    try desk.entry(30, 60, on: issue412, note: "😀 and more")

    let comment = try desk.row("ACM-412").comment
    #expect(comment == long + ";")
    #expect(comment.utf16.count <= TimeReview.commentLimit)
}

@Test func `his own comment wins over the notes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412, note: "Review the checkout PR")

    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)

    #expect(try desk.row("ACM-412").comment == "Checkout fixed")
}

@Test func `an emptied comment offers the notes again, the limit the owner accepted`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412, note: "Review the checkout PR")
    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)

    try desk.row("ACM-412").keep(comment: "", in: desk.context)

    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}

@Test func `a row that holds a worklog, or may, keeps what it had and is never offered the notes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.entry(60, 90, on: issue415, note: "Currency fix")
    try desk.sentPush("ACM-412", id: "30001", minutes: 60)
    try desk.sentPush("ACM-415", id: nil, minutes: 30, isUnknown: true)

    #expect(try desk.row("ACM-412").comment == "")
    #expect(try desk.row("ACM-415").comment == "")
    #expect(try stateLines(desk.review()).first == "ACM-412 sent -")
}

@Test func `a row whose only push is a failed send is still offered the notes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.sentPush("ACM-412", id: nil, minutes: 0).failure = .unreachable
    try desk.context.save()

    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}

@MainActor
@Test func `sending keeps the offered comment as his, so a later note leaves the sent row unchanged`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    let entry = try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    #expect(try desk.changeCount() == 0)

    try await desk.sendDay(through: tracker)

    #expect(try desk.push("ACM-412").sentComment == "Review the checkout PR")
    #expect(try await tracker.kept("30001", on: "ACM-412")?.comment == "Review the checkout PR")
    #expect(try desk.changeCount() == 1)
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")

    entry.note = "Something else entirely"
    try desk.context.save()

    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
    #expect(try await desk.sendDay(through: tracker).isEmpty)
}

@MainActor
@Test func `sending a row with no comment keeps no change for it`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)

    try await desk.sendDay(through: tracker)

    #expect(try desk.changeCount() == 0)
    #expect(try desk.push("ACM-412").sentComment == "")
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
}

@MainActor
@Test func `sending keeps his own comment in the change he already had, never a second one`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)

    try await desk.sendDay(through: tracker)

    #expect(try desk.changeCount() == 1)
    #expect(try desk.push("ACM-412").sentComment == "Checkout fixed")
    #expect(try desk.row("ACM-412").comment == "Checkout fixed")
}
