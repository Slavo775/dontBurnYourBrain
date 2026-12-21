@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #177: a row that holds no worklog and no comment of his offers its
// work entries' notes as the comment, each once, in the order of their
// starts. What sending sends is kept as his own comment, so a later note
// never turns a sent row changed. Card #205: meetings give their notes too,
// those made from the calendar included. Breaks give none.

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

@Test func `meetings give their notes to the offered comment, and breaks give none`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412, note: "Review the checkout PR")
    try desk.entry(30, 45, on: issue412, kind: .break, note: "Coffee")
    try desk.entry(45, 75, on: issue412, kind: .meeting, note: "Acme design review")

    let row = try desk.row("ACM-412")
    #expect(row.comment == "Review the checkout PR; Acme design review")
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

@Test func `an entry made from the calendar gives its note, as a meeting and once changed to work`() throws {
    let desk = try ReviewDesk()
    let changed = try desk.entry(0, 30, on: issue412, kind: .meeting, note: "Acme design review")
    changed.calendarEventKey = "acme-design-review"
    changed.kind = .work
    try desk.entry(30, 60, on: issue412, note: "Review the checkout PR")
    let meeting = try desk.entry(60, 90, on: issue415, kind: .meeting, note: "Globex planning")
    meeting.calendarEventKey = "globex-planning"
    try desk.context.save()

    #expect(try desk.row("ACM-412").comment == "Acme design review; Review the checkout PR")
    #expect(try desk.row("ACM-415").comment == "Globex planning")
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

/// The changes kept in the store, read from a new context, each as `minutes comment`.
func storedChanges(_ desk: ReviewDesk) throws -> [String] {
    try ModelContext(desk.issues.desk.container).fetch(FetchDescriptor<ReviewChange>()).map {
        "\($0.minutes.map(String.init) ?? "-") \($0.comment)"
    }
}

@MainActor
@Test(arguments: [IssueTrackerError.noPermission, .unreachable, .notFound, .signInRefused, .busy])
func `a refused add leaves no change, and the row offers the notes again`(error: IssueTrackerError) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    tracker.fail("add ACM-412", with: error)

    try await desk.sendDay(through: tracker)

    #expect(try !desk.push("ACM-412").isOutcomeUnknown)
    #expect(try desk.push("ACM-412").failure == WorklogFailure(error))
    #expect(try storedChanges(desk).isEmpty)
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}

@MainActor
@Test func `a refused add gives his own comment back, and a change made only for the time keeps no comment`(
) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.entry(60, 90, on: issue415, note: "Currency fix")
    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)
    try desk.row("ACM-415").keep(45 * 60, in: desk.context)
    tracker.fail("add ACM-412", with: IssueTrackerError.unreachable)
    tracker.fail("add ACM-415", with: IssueTrackerError.noPermission)

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.comment) == ["Checkout fixed", "Currency fix"])
    #expect(try storedChanges(desk).sorted() == ["- Checkout fixed", "45 "])
    #expect(try desk.row("ACM-412").comment == "Checkout fixed")
    #expect(try desk.row("ACM-415").comment == "Currency fix")
    #expect(try desk.row("ACM-415").ownTime == 45 * 60)
}

@MainActor
@Test func `an add with no answer keeps the comment as sent, since the worklog may be there`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    tracker.loseAnswer(toAdd: "ACM-412")

    try await desk.sendDay(through: tracker)

    #expect(try desk.push("ACM-412").isOutcomeUnknown)
    #expect(try storedChanges(desk) == ["- Review the checkout PR"])
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}

@MainActor
@Test(arguments: [IssueTrackerError.noAnswer, .unexpectedResponse])
func `an add whose outcome is unknown keeps the comment as sent`(error: IssueTrackerError) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.row("ACM-412").keep(45 * 60, in: desk.context)
    tracker.fail("add ACM-412", with: error)

    try await desk.sendDay(through: tracker)

    #expect(try desk.push("ACM-412").isOutcomeUnknown)
    #expect(try storedChanges(desk) == ["45 Review the checkout PR"])
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")

    try desk.entry(60, 70, on: issue412, note: "Something else")
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}

// Round 3: rows stay open to edits while "Sending…" shows. The undo of a
// refused add reads the row again, so an edit he made while the add was out
// stays.

/// Sends nine's day with the add of ACM-412 held, runs `edit` while it is
/// held, as he would while "Sending…" shows, and then lets the add end with
/// `error`. The fake takes the add before it throws, but for the sender a
/// refusal proves nothing was made, so it undoes the comment it kept.
@MainActor
private func sendDay(_ desk: ReviewDesk, editingWhileAdding edit: () throws -> Void) async throws {
    let tracker = WorklogTracker()
    let sender = desk.sender(tracker)
    let steps = try await sender.prepare(desk.review())
    #expect(steps.map(\.comment) == ["Review the checkout PR"])
    tracker.hold("add ACM-412")
    tracker.loseAnswer(toAdd: "ACM-412", with: IssueTrackerError.notFound)

    let sending = Task { @MainActor in try await sender.send(steps) { sentTime } }
    try await tracker.waitUntilHolding("add ACM-412")
    try edit()
    tracker.release("add ACM-412")
    try #require(await end(of: sending), "The send never ended").get()

    #expect(try desk.push("ACM-412").failure == .unknownIssue)
    #expect(try !desk.push("ACM-412").isOutcomeUnknown)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a comment he writes while a refused add is out stays, and the change it made is kept`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")

    try await sendDay(desk) {
        try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)
    }

    #expect(try storedChanges(desk) == ["- Checkout fixed"])
    #expect(try desk.row("ACM-412").comment == "Checkout fixed")
}

@MainActor
@Test(.timeLimit(.minutes(1)), arguments: [false, true])
func `a time or a left out he sets while a refused add is out stays, and only the sent comment goes`(
    isLeftOut: Bool,
) async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")

    try await sendDay(desk) {
        if isLeftOut {
            try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
        } else {
            try desk.row("ACM-412").keep(45 * 60, in: desk.context)
        }
    }

    // Kept while its models are read: they need their context.
    let fresh = ModelContext(desk.issues.desk.container)
    let stored = try fresh.fetch(FetchDescriptor<ReviewChange>())
    #expect(stored.map(\.comment) == [""])
    #expect(stored.map(\.minutes) == [isLeftOut ? nil : 45])
    #expect(stored.map(\.isLeftOut) == [isLeftOut])
    let row = try desk.row("ACM-412")
    #expect(row.comment == "Review the checkout PR")
    #expect(row.isLeftOut == isLeftOut)
    #expect(row.ownTime == (isLeftOut ? nil : TimeInterval(45 * 60)))
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `on a change he had, a comment he writes while a refused add is out stays, not the one before`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")
    try desk.row("ACM-412").keep(45 * 60, in: desk.context)

    try await sendDay(desk) {
        try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)
    }

    #expect(try storedChanges(desk) == ["45 Checkout fixed"])
    #expect(try desk.row("ACM-412").comment == "Checkout fixed")
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `with no edit while a refused add is out, the change it made goes, as before`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412, note: "Review the checkout PR")

    try await sendDay(desk) {}

    #expect(try storedChanges(desk).isEmpty)
    #expect(try desk.row("ACM-412").comment == "Review the checkout PR")
}
