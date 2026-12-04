@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110: what he changes in a row is his. The tracked number stays beside
// his, nothing rounds it again, and the stored entries are never touched.

@Test func `a row he changed keeps his number, his comment and left out, beside the tracked time`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 181, on: issue412)
    try desk.entry(181, 234, on: issue415)
    let stored = try entries(desk.context).map { "\($0.start)–\($0.end.map { "\($0)" } ?? "")" }

    try desk.row("ACM-412").keep(wholeMinutes(191), in: desk.context)
    try desk.row("ACM-412").keep(comment: "Checkout fixed", in: desk.context)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)

    let review = try desk.review()
    let changed = review.rows[0]
    #expect(changed.time.tracked == wholeMinutes(181))
    #expect(changed.rounded == wholeMinutes(180))
    #expect(changed.ownTime == wholeMinutes(191))
    #expect(changed.toTracker == wholeMinutes(191))
    #expect(changed.difference == wholeMinutes(10))
    #expect(changed.comment == "Checkout fixed")
    #expect(reviewLines(review) == ["Web shop ACM-412 181/0 → 191", "Web shop ACM-415 53/0 → 60 out"])
    #expect(review.rows.map(\.isSendable) == [true, false])
    #expect(review.tracked == wholeMinutes(234))
    #expect(review.toSend == wholeMinutes(191))
    // One stored change per row, however often he changes it, and the entries stay as they were.
    #expect(try desk.changeCount() == 2)
    #expect(try entries(desk.context).map { "\($0.start)–\($0.end.map { "\($0)" } ?? "")" } == stored)

    try desk.row("ACM-415").keep(isLeftOut: false, in: desk.context)
    #expect(try desk.review().toSend == wholeMinutes(191 + 60))
    #expect(try desk.changeCount() == 2)
}

@Test func `his number is kept in whole minutes from 0:00 to 24:00, and a number off the steps stays his`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 181, on: issue412)

    try desk.row("ACM-412").keep(wholeMinutes(25 * 60), in: desk.context)
    #expect(try desk.row("ACM-412").toTracker == wholeMinutes(24 * 60))
    #expect(try desk.row("ACM-412").stepped(1) == wholeMinutes(24 * 60))

    try desk.row("ACM-412").keep(-wholeMinutes(5), in: desk.context)
    #expect(try desk.row("ACM-412").toTracker == 0)
    #expect(try desk.row("ACM-412").ownTime == 0)
    #expect(try desk.row("ACM-412").stepped(-1) == 0)

    try desk.row("ACM-412").keep(wholeMinutes(191) + 40, in: desk.context)
    let offGrid = try desk.row("ACM-412")
    #expect(offGrid.toTracker == wholeMinutes(191))
    // 3:11 and a step of 15 give 3:26 and 2:56.
    #expect(offGrid.stepped(1) == wholeMinutes(206))
    #expect(offGrid.stepped(-1) == wholeMinutes(176))
}

@Test func `new time on a row he changed moves the tracked and rounded numbers and leaves his alone`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.row("ACM-412").keep(wholeMinutes(60), in: desk.context)

    try desk.entry(60, 150, on: issue412)

    let row = try desk.row("ACM-412")
    #expect(row.time.tracked == wholeMinutes(140))
    #expect(row.rounded == wholeMinutes(135))
    #expect(row.toTracker == wholeMinutes(60))
    #expect(row.difference == wholeMinutes(-80))
}

@Test func `a change belongs to its day, its project and its issue`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412)
    try desk.entry(30, 60, on: nil)
    // The same issue a day later.
    try desk.entry(1440, 1470, on: issue412)
    try desk.row("ACM-412").keep(comment: "The first day", in: desk.context)
    try desk.row("ACM-412").keep(wholeMinutes(45), in: desk.context)

    let nextDay = try desk.row("ACM-412", day: at(1440), now: at(2000))
    #expect(nextDay.comment.isEmpty)
    #expect(nextDay.ownTime == nil)
    #expect(try desk.row(nil).comment.isEmpty)
    #expect(try desk.row(nil).ownTime == nil)
    #expect(try desk.row("ACM-412").comment == "The first day")
    #expect(try desk.row("ACM-412").day == prague.startOfDay(for: nine))
}

@Test func `the row without an issue is never sent, even when nothing leaves it out`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: nil)
    try desk.entry(40, 50, on: nil)

    let row = try desk.row(nil)

    #expect(try desk.review().rows.count == 1)
    #expect(row.time.tracked == wholeMinutes(40))
    #expect(!row.isLeftOut)
    #expect(!row.isSendable)
    #expect(try desk.review().toSend == 0)
}

@Test func `a comment is kept cut at Jira's limit, whole characters only`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412)
    let roomForOne = String(repeating: "a", count: TimeReview.commentLimit - 1)

    try desk.row("ACM-412").keep(comment: roomForOne + "😀 and more", in: desk.context)

    #expect(try desk.row("ACM-412").comment == roomForOne)
}
