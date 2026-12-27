@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #256: when a comment typed in Time review is saved. Time is passed in,
// so no test waits.

/// The moment `seconds` after nine.
private func second(_ seconds: TimeInterval) -> Date {
    nine.addingTimeInterval(seconds)
}

/// Drafts over a review desk that write each save down and keep it in the store.
@MainActor
private final class DraftDesk {
    let desk: ReviewDesk
    private(set) var saves: [String] = []
    private(set) lazy var drafts = CommentDrafts { [unowned self] row, text in
        saves.append("\(row.issue?.key ?? "-") \(text)")
        do {
            try row.keep(comment: text, in: desk.context)
        } catch {
            Issue.record(error)
        }
    }

    /// A day with an hour on ACM-412 and one on ACM-415.
    init() throws {
        desk = try ReviewDesk()
        try desk.issues.webShopEntry(0, 60, on: issue412)
        try desk.issues.webShopEntry(60, 120, on: issue415)
    }

    /// Types `texts` over `row`, one every tenth of a second from `start` on.
    func type(_ texts: [String], over row: TimeReview.Row, from start: TimeInterval = 0) {
        for (number, text) in texts.enumerated() {
            drafts.type(text, over: row, at: second(start + TimeInterval(number) / 10))
        }
    }
}

@MainActor
@Test func `a comment typed without a pause is saved once, half a second after the last key`() throws {
    let desk = try DraftDesk()
    let row = try desk.desk.row("ACM-412")

    desk.type(["a", "ab", "abc"], over: row)
    #expect(desk.drafts.nextSave == second(0.7))
    desk.drafts.savePaused(at: second(0.5))
    desk.drafts.savePaused(at: second(0.69))
    #expect(desk.saves.isEmpty)
    desk.drafts.savePaused(at: second(0.7))
    #expect(desk.saves == ["ACM-412 abc"])
    desk.drafts.savePaused(at: second(9))

    #expect(desk.saves == ["ACM-412 abc"])
    #expect(desk.drafts.nextSave == nil)
    #expect(try desk.desk.row("ACM-412").comment == "abc")
}

@MainActor
@Test func `a word typed and deleted again makes two saves at most`() throws {
    let desk = try DraftDesk()
    let row = try desk.desk.row("ACM-412")

    desk.type(["a", "ab", "abc"], over: row)
    desk.drafts.savePaused(at: second(1))
    desk.type(["ab", "a", ""], over: row, from: 2)
    desk.drafts.savePaused(at: second(3))
    #expect(desk.saves == ["ACM-412 abc", "ACM-412 "])

    // Without a pause between, only what is left at the end, which may be nothing new.
    desk.type(["x", ""], over: row, from: 4)
    desk.drafts.savePaused(at: second(5))
    #expect(desk.saves.count == 3)
    #expect(try desk.desk.row("ACM-412").comment.isEmpty)
}

@MainActor
@Test func `the field shows what was typed, also while the row still has the comment before`() throws {
    let desk = try DraftDesk()
    let row = try desk.desk.row("ACM-412")
    #expect(desk.drafts.text(of: row).isEmpty)

    desk.type(["a", "ab"], over: row)
    #expect(desk.drafts.text(of: row) == "ab")
    desk.drafts.savePaused(at: second(1))
    // `row` is the one drawn before the save.
    #expect(row.comment.isEmpty)
    #expect(desk.drafts.text(of: row) == "ab")

    desk.drafts.leave(row)
    #expect(try desk.drafts.text(of: desk.desk.row("ACM-412")) == "ab")
    #expect(desk.saves.count == 1)
}

@MainActor
@Test func `leaving the field or pressing Return saves at once, and nothing that is saved already`() throws {
    let desk = try DraftDesk()
    let row = try desk.desk.row("ACM-412")

    desk.type(["a"], over: row)
    desk.drafts.leave(row)
    desk.drafts.leave(row)

    #expect(desk.saves == ["ACM-412 a"])
    #expect(desk.drafts.nextSave == nil)
}

@MainActor
@Test func `a text the field writes back with no key pressed is not saved`() throws {
    let desk = try DraftDesk()
    try desk.desk.row("ACM-412").keep(comment: "Fixed the loop", in: desk.desk.context)
    let row = try desk.desk.row("ACM-412")

    desk.drafts.type("Fixed the loop", over: row, at: nine)
    #expect(desk.drafts.nextSave == nil)
    desk.type(["Fixed it"], over: row)
    desk.drafts.type("Fixed it", over: row, at: second(0.4))

    #expect(desk.drafts.nextSave == second(0.5))
    let saved = desk.drafts.saveAll()
    #expect(saved)
    #expect(desk.saves == ["ACM-412 Fixed it"])
}

@MainActor
@Test func `everything that waits is saved before a send and as the app quits, once`() throws {
    let desk = try DraftDesk()
    try desk.type(["first"], over: desk.desk.row("ACM-412"))
    try desk.type(["second"], over: desk.desk.row("ACM-415"))

    let saved = desk.drafts.saveAll()
    let savedAgain = desk.drafts.saveAll()

    #expect(saved)
    #expect(!savedAgain)
    #expect(desk.saves.sorted() == ["ACM-412 first", "ACM-415 second"])
    #expect(try desk.desk.review().rows.map(\.comment) == ["first", "second"])
}

@MainActor
@Test func `another day's row on the same issue shows its own comment, and leaving the day saves what waits`() throws {
    let desk = try DraftDesk()
    let tomorrow = at(24 * 60)
    _ = try desk.desk.issues.webShopEntry(24 * 60, 25 * 60, on: issue412)
    let next = try desk.desk.row("ACM-412", day: tomorrow, now: at(26 * 60))

    try desk.type(["half a word"], over: desk.desk.row("ACM-412"))
    #expect(desk.drafts.text(of: next).isEmpty)
    desk.drafts.leaveAll()

    #expect(desk.saves == ["ACM-412 half a word"])
    #expect(desk.drafts.nextSave == nil)
    #expect(try desk.desk.row("ACM-412", day: tomorrow, now: at(26 * 60)).comment.isEmpty)
}

@MainActor
@Test func `a comment is cut as it is typed to what the row's tracker takes`() throws {
    let desk = try DraftDesk()
    let row = try desk.desk.row("ACM-412")
    let long = String(repeating: "a", count: row.commentLimit + 1)

    desk.drafts.type(long, over: row, at: nine)

    #expect(desk.drafts.text(of: row).count == row.commentLimit)
}

@MainActor
@Test func `only the review's own marks change nothing else in the window`() throws {
    let desk = try DraftDesk()
    let id = UUID()
    let change = ReviewChange(day: nine, projectID: id, issueKey: "ACM-412")
    let push = WorklogPush(day: nine, projectID: id, issueKey: "ACM-412", trackerAccountID: id)
    let entry = try desk.desk.issues.webShopEntry(200, 210, on: issue412)

    #expect(TimeReview.holdsAll([change]))
    #expect(TimeReview.holdsAll([change, push]))
    #expect(!TimeReview.holdsAll([change, entry]))
    #expect(!TimeReview.holdsAll([desk.desk.webShop]))
    #expect(!TimeReview.holdsAll([AcceptedProposal(day: nine, projectID: id, issueKey: "ACM-412")]))
}
