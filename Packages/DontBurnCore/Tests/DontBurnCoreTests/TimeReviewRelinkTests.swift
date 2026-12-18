@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110, the owner's decision 3: changing a row's issue relinks that day's
// entries of the row, so History shows the same, and rows that end on one
// issue are one row. A refusal changes nothing.

/// History's time per issue key on the day of nine, as card #109 counts it.
private func historyIssues(_ desk: ReviewDesk) throws -> [String: Int] {
    let totals = try RangeTotals.tally([DayLog(day: nine, in: desk.context, now: at(600), calendar: prague)]).totals
    let issues = totals.flatMap(\.projects).flatMap(\.issues)
    return Dictionary(uniqueKeysWithValues: issues.map { ($0.key, Int($0.time.tracked / 60)) })
}

/// The stored changes, each as `key comment`, with `-` for no issue, sorted.
private func changeLines(_ desk: ReviewDesk) throws -> [String] {
    try desk.context.fetch(FetchDescriptor<ReviewChange>()).map { "\($0.issueKey ?? "-") \($0.comment)" }.sorted()
}

@Test func `a row moved to another row's issue merges into it, and History shows the same`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.entry(90, 100, on: issue412)

    try desk.row("ACM-415").relink(to: issue412, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 90/0 → 90"])
    #expect(try entryLines(desk.context) == ["work 0–50 ACM-412", "work 60–90 ACM-412", "work 90–100 ACM-412"])
    #expect(try historyIssues(desk) == ["ACM-412": 90])
}

@Test func `choosing an issue for the time without one moves it to that issue's row`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(50, 73, on: nil)

    try desk.row(nil).relink(to: issue398, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-398 23/0 → 30", "Web shop ACM-412 50/0 → 45"])
    #expect(try desk.review().toSend == wholeMinutes(75))
    #expect(try historyIssues(desk) == ["ACM-398": 23, "ACM-412": 50])
    #expect(try desk.row("ACM-398").issue?.title == issue398.title)
}

@Test func `taking the issue off moves the row's time and its changes to the row without an issue`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(50, 60, on: nil)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)

    try desk.row("ACM-412").relink(to: nil, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop - 60/0 → 60"])
    #expect(try linkCount(desk.context) == 0)
    #expect(try changeLines(desk) == ["- Checkout"])
}

@Test func `his changes move with the row onto an issue with no row, and a merge keeps only both comments`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.entry(90, 120, on: nil)
    try desk.row("ACM-415").keep(comment: "Currency", in: desk.context)
    try desk.row("ACM-415").keep(wholeMinutes(40), in: desk.context)

    // ACM-398 has no row yet, so the changes go along.
    try desk.row("ACM-415").relink(to: issue398, in: desk.context, at: at(600))
    let moved = try desk.row("ACM-398")
    #expect(moved.comment == "Currency")
    #expect(moved.ownTime == wholeMinutes(40))
    #expect(try changeLines(desk) == ["ACM-398 Currency"])

    // ACM-412 has a row: the rows become one, with the target's comment first and no number of his.
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    try desk.row("ACM-398").relink(to: issue412, in: desk.context, at: at(600))
    let merged = try desk.row("ACM-412")
    #expect(merged.comment == "Checkout; Currency")
    #expect(merged.ownTime == nil)
    #expect(merged.time.tracked == wholeMinutes(80))
    #expect(try changeLines(desk) == ["ACM-412 Checkout; Currency"])
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 80/0 → 75", "Web shop - 30/0 → 30"])
}

@Test func `a merged row drops both numbers and left out, so it goes with the rounded time and is sent`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.row("ACM-412").keep(wholeMinutes(60), in: desk.context)
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    try desk.row("ACM-415").keep(wholeMinutes(40), in: desk.context)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)
    #expect(try desk.review().toSend == 0)

    try desk.row("ACM-415").relink(to: issue412, in: desk.context, at: at(600))

    let merged = try desk.row("ACM-412")
    #expect(merged.ownTime == nil)
    #expect(!merged.isLeftOut)
    #expect(merged.isSendable)
    #expect(merged.toTracker == merged.rounded)
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 80/0 → 75"])
    #expect(try desk.review().toSend == wholeMinutes(75))
    // Nothing of his is left to keep: no comment on either row.
    #expect(try desk.changeCount() == 0)
}

@Test func `a merge keeps the one comment that is not empty, on either side`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.entry(90, 120, on: issue398)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    try desk.row("ACM-415").keep(wholeMinutes(40), in: desk.context)
    try desk.row("ACM-398").keep(comment: "Checklist", in: desk.context)

    // The target's comment alone.
    try desk.row("ACM-415").relink(to: issue412, in: desk.context, at: at(600))
    #expect(try desk.row("ACM-412").comment == "Checkout")
    #expect(try changeLines(desk) == ["ACM-398 Checklist", "ACM-412 Checkout"])

    // The moved row's comment alone, when the target has none.
    try desk.row("ACM-412").keep(comment: "", in: desk.context)
    try desk.row("ACM-398").relink(to: issue412, in: desk.context, at: at(600))
    #expect(try desk.row("ACM-412").comment == "Checklist")
    #expect(try changeLines(desk) == ["ACM-412 Checklist"])
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 110/0 → 105"])
}

@Test func `the joined comment is cut at Jira's limit without splitting a character`() throws {
    let limit = TimeReview.commentLimit
    func merged(_ target: String, _ moved: String) throws -> String {
        let desk = try ReviewDesk()
        try desk.entry(0, 50, on: issue412)
        try desk.entry(60, 90, on: issue415)
        try desk.row("ACM-412").keep(comment: target, in: desk.context)
        try desk.row("ACM-415").keep(comment: moved, in: desk.context)
        try desk.row("ACM-415").relink(to: issue412, in: desk.context, at: at(600))
        return try desk.row("ACM-412").comment
    }
    let roomForTwo = String(repeating: "a", count: limit - 4)
    let roomForOne = String(repeating: "a", count: limit - 3)

    // "; " and an emoji of two units fill the limit exactly.
    #expect(try merged(roomForTwo, "😀") == roomForTwo + "; 😀")
    // One unit short: the emoji is left out whole, and the cut is never inside it.
    #expect(try merged(roomForOne, "😀 and more") == roomForOne + "; ")
    #expect(try merged(roomForOne, "😀 and more").utf16.count == limit - 1)
}

@Test func `a move onto an issue with no row replaces a change kept for that issue, and the moved row's win`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    let checklist = try desk.entry(60, 90, on: issue398)
    try desk.entry(90, 120, on: issue415)
    try desk.row("ACM-398").keep(comment: "Old checklist", in: desk.context)
    try desk.row("ACM-398").keep(wholeMinutes(15), in: desk.context)
    // The entry sheet moves the entry to ACM-412, so ACM-398's change belongs to no row.
    try checklist.link(fitting: issue412)
    try desk.context.save()
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 80/0 → 75", "Web shop ACM-415 30/0 → 30"])
    #expect(try changeLines(desk) == ["ACM-398 Old checklist"])
    try desk.row("ACM-415").keep(comment: "Currency", in: desk.context)
    try desk.row("ACM-415").keep(wholeMinutes(40), in: desk.context)

    try desk.row("ACM-415").relink(to: issue398, in: desk.context, at: at(600))

    let moved = try desk.row("ACM-398")
    #expect(moved.comment == "Currency")
    #expect(moved.ownTime == wholeMinutes(40))
    #expect(try changeLines(desk) == ["ACM-398 Currency"])
}

@Test func `a move with no changes onto an issue with no row drops the change kept for that issue`() throws {
    let desk = try ReviewDesk()
    let checklist = try desk.entry(60, 90, on: issue398)
    try desk.entry(90, 120, on: issue415)
    try desk.row("ACM-398").keep(comment: "Old checklist", in: desk.context)
    try checklist.link(fitting: issue415)
    try desk.context.save()

    try desk.row("ACM-415").relink(to: issue398, in: desk.context, at: at(600))

    #expect(try desk.row("ACM-398").comment.isEmpty)
    #expect(try desk.changeCount() == 0)
}

@Test func `taking the issue off onto the row without an issue merges the same way`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.row("ACM-415").keep(comment: "Currency", in: desk.context)
    try desk.row("ACM-415").keep(wholeMinutes(40), in: desk.context)
    // No row without an issue yet, so ACM-415's changes go along.
    try desk.row("ACM-415").relink(to: nil, in: desk.context, at: at(600))
    #expect(try desk.row(nil).ownTime == wholeMinutes(40))
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    try desk.row("ACM-412").keep(wholeMinutes(60), in: desk.context)
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)

    try desk.row("ACM-412").relink(to: nil, in: desk.context, at: at(600))

    let merged = try desk.row(nil)
    #expect(merged.comment == "Currency; Checkout")
    #expect(merged.ownTime == nil)
    #expect(!merged.isLeftOut)
    #expect(!merged.isSendable)
    #expect(try reviewLines(desk.review()) == ["Web shop - 80/0 → 75"])
    #expect(try changeLines(desk) == ["- Currency; Checkout"])
}

@Test func `the same issue again changes nothing`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    let renamed = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "Another title")

    try desk.row("ACM-412").relink(to: renamed, in: desk.context, at: at(600))

    #expect(try desk.row("ACM-412").issue?.title == issue412.title)
    #expect(try changeLines(desk) == ["ACM-412 Checkout"])
}

@Test func `a row with a running entry is refused and nothing changes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(-120, -60, on: issue412)
    try desk.row("ACM-412", now: at(-30)).keep(comment: "Checkout", in: desk.context)
    try desk.issues.startWebShop(on: issue412)
    let row = try desk.row("ACM-412", now: at(30))
    #expect(row.time.tracked == wholeMinutes(90))

    #expect(throws: EntryChangeError.runningBlock) {
        try row.relink(to: issue415, in: desk.context, at: at(30))
    }

    #expect(try entryLines(desk.context) == ["work -120–-60 ACM-412", "work 0–… ACM-412"])
    #expect(try changeLines(desk) == ["ACM-412 Checkout"])
    #expect(try reviewLines(desk.review(now: at(30))) == ["Web shop ACM-412 90/0 → 90"])
}

@Test func `a finished entry of a block that still runs is refused too`() throws {
    let desk = try ReviewDesk()
    try desk.issues.startWebShop(on: issue412)
    // Twenty minutes in, the block goes on with ACM-415, so ACM-412's row holds only a finished entry.
    try desk.issues.engine.changeIssue(to: issue415, at: at(20))
    let row = try desk.row("ACM-412", now: at(40))
    #expect(row.entries.allSatisfy { $0.end != nil })

    #expect(throws: EntryChangeError.runningBlock) {
        try row.relink(to: issue398, in: desk.context, at: at(40))
    }
    #expect(try entryLines(desk.context) == ["work 0–20 ACM-412", "work 20–… ACM-415"])
}

@Test func `a block that ended since the review was read is settled first, and its entries take the issue`() throws {
    let desk = try ReviewDesk()
    try desk.issues.startWebShop(on: issue412)
    let row = try desk.row("ACM-412", now: at(30))

    try row.relink(to: issue415, in: desk.context, at: at(90))

    #expect(try entryLines(desk.context) == ["work 0–60 ACM-415"])
    #expect(try reviewLines(desk.review(now: at(90))) == ["Web shop ACM-415 60/0 → 60"])
}

@Test func `an issue the project cannot take is refused and nothing changes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(50, 60, on: issue412)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)

    #expect(throws: IssueLinkError.self) {
        try desk.row("ACM-412").relink(to: card31, in: desk.context, at: at(600))
    }

    #expect(try entryLines(desk.context) == ["work 0–50 ACM-412", "work 50–60 ACM-412"])
    #expect(try changeLines(desk) == ["ACM-412 Checkout"])
}

@Test func `an entry across midnight takes the issue on both days, and only the reviewed day's changes move`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412)
    // 23:30 to 00:45 in Prague.
    try desk.entry(810, 885, on: issue412)
    let nextDay = at(900)
    let now = at(2000)
    try desk.row("ACM-412", now: now).keep(comment: "The first day", in: desk.context)
    try desk.row("ACM-412", day: nextDay, now: now).keep(comment: "The second day", in: desk.context)

    try desk.row("ACM-412", day: nextDay, now: now).relink(to: issue415, in: desk.context, at: now)

    #expect(try reviewLines(desk.review(day: nextDay, now: now)) == ["Web shop ACM-415 45/0 → 45"])
    #expect(try desk.row("ACM-415", day: nextDay, now: now).comment == "The second day")
    #expect(try reviewLines(desk.review(now: now)) == ["Web shop ACM-412 30/0 → 30", "Web shop ACM-415 30/0 → 30"])
    #expect(try desk.row("ACM-412", now: now).comment == "The first day")
    #expect(try desk.row("ACM-415", now: now).comment.isEmpty)
}

// MARK: - The picker that changes a row's issue

// Card #221: it lists the project's recent tracker issues and keys typed by
// hand, never an own task, since Time review never shows one and a pick
// there would move the row's time out of it.

@Test func `a row's picker lists the recent Jira and typed issues in order, and no own task`() throws {
    let desk = try ReviewDesk()
    let footer = try #require(desk.ownTasks("Update the footer links", in: desk.webShop).first)
    try desk.entry(0, 10, on: issue412)
    try desk.entry(10, 20, on: typed413)
    try desk.entry(20, 30, on: footer.issue)
    try desk.entry(30, 40, on: issue415)
    // The project's own list names the task, as the entry form's picker shows it.
    #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-415", footer.issue.key, "ACM-413", "ACM-412"])

    let review = try desk.review()

    #expect(reviewLines(review) == [
        "Web shop ACM-412 10/0 → 15", "Web shop ACM-413 10/0 → 15", "Web shop ACM-415 10/0 → 15",
    ])
    for row in review.rows {
        #expect(row.recentIssues.map(\.key) == ["ACM-415", "ACM-413", "ACM-412"])
    }
}

@Test func `in a project without own tasks, a row's picker lists the project's recent issues as before`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 10, on: issue412)
    try desk.entry(10, 20, on: typed413)
    try desk.entry(20, 30, on: issue415)
    try desk.entry(30, 40, on: issue412)

    let row = try desk.row("ACM-415")

    #expect(!desk.webShop.usesOwnTasks)
    #expect(row.recentIssues == desk.webShop.recentIssues())
    #expect(row.recentIssues.map(\.key) == ["ACM-412", "ACM-415", "ACM-413"])
}
