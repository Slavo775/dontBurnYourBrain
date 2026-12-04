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

@Test func `his changes move with the row, unless the row it joins has changes of its own, which win`() throws {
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

    // ACM-412's own comment wins, and the moved one is gone.
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    try desk.row("ACM-398").relink(to: issue412, in: desk.context, at: at(600))
    let merged = try desk.row("ACM-412")
    #expect(merged.comment == "Checkout")
    #expect(merged.ownTime == nil)
    #expect(merged.time.tracked == wholeMinutes(80))
    #expect(try changeLines(desk) == ["ACM-412 Checkout"])
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 80/0 → 75", "Web shop - 30/0 → 30"])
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
