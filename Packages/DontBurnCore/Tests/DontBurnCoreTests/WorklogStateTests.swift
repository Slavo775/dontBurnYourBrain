@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #111: each row's state in its tracker and what pressing Send does with
// it. A row left out is never added, the row without an issue never sends, a
// row at 0:00 is never added, and a sent row left out or at 0:00 is removed.

/// `ACM-436`, a Web shop issue the sample Jira finds only by its key.
private let issue436 = SampleData.otherIssues[0]

@Test func `before anything is sent, a row is to send, left out, at nothing, or without an issue`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: issue415)
    try desk.entry(100, 105, on: issue398)
    try desk.entry(110, 130, on: nil)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)

    #expect(try stateLines(desk.review()) == [
        "ACM-398 nothingToSend -", "ACM-412 toSend add", "ACM-415 leftOut -", "- noIssue -",
    ])
}

@Test func `a row set to 0:00 is never added, and the row without an issue never sends, even with a number`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 90, on: nil)
    try desk.row("ACM-412").keep(0, in: desk.context)
    try desk.row(nil).keep(wholeMinutes(45), in: desk.context)

    #expect(try stateLines(desk.review()) == ["ACM-412 nothingToSend -", "- noIssue -"])
    #expect(try TimeReview.waitingCount(in: desk.context, now: at(600), calendar: prague, keepsTime: sampleKeepsTime)
        == 0)
}

@Test func `a sent row is in the tracker until his hours or comment differ from what was sent`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])

    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 changed(trackerSeconds: 3600) update"])

    try desk.row("ACM-412").keep(comment: "", in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])

    try desk.row("ACM-412").keep(wholeMinutes(75), in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 changed(trackerSeconds: 3600) update"])
}

@Test func `new tracked time alone changes nothing that was sent while his number holds`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.row("ACM-412").keep(wholeMinutes(60), in: desk.context)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)

    try desk.entry(70, 100, on: issue412)

    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
}

@Test func `a sent row left out or set to 0:00 is removed`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60, comment: "Currency fix")
    try desk.row("ACM-415").keep(comment: "Currency fix", in: desk.context)

    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    try desk.row("ACM-415").keep(0, in: desk.context)

    #expect(try stateLines(desk.review()) == ["ACM-412 toRemove remove", "ACM-415 toRemove remove"])
}

@Test func `a sent row whose time is gone stays with 0:00 tracked, going as sent, so it can be removed`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30, start: at(-60))

    let row = try desk.row("ACM-398")
    #expect(row.time.tracked == 0)
    #expect(row.toTracker == wholeMinutes(30))
    #expect(row.start == at(-60))
    #expect(row.issue?.trackerKind == .jira)
    #expect(try stateLines(desk.review()) == ["ACM-398 sent -", "ACM-412 toSend add"])

    try row.keep(isLeftOut: true, in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-398 toRemove remove", "ACM-412 toSend add"])
}

@Test func `a push that never reached the tracker gives no row once its time is gone`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-398", id: nil, minutes: 30).failure = .unreachable

    #expect(try stateLines(desk.review()) == ["ACM-412 toSend add"])
}

@Test func `a row whose time came through another account than the project's is not sent`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    let other = TrackerAccount(kind: .jira, baseAddress: "https://acme-two.example", displayName: "Acme Jira 2")
    desk.context.insert(other)
    desk.webShop.trackerAccount = other
    try desk.context.save()

    #expect(try stateLines(desk.review()) == ["ACM-412 otherAccount -"])
}

@Test func `a sent row whose account is gone does nothing, even left out`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 45).trackerAccountID = UUID()
    #expect(try stateLines(desk.review()) == ["ACM-412 accountGone -"])

    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 accountGone -"])
}

@Test func `a failed row keeps its reason and waits for the button, and left out it is never sent`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.sentPush("ACM-412", id: nil, minutes: 0).failure = .unreachable
    try desk.sentPush("ACM-415", id: "20001", minutes: 60).failure = .busy
    try desk.row("ACM-415").keep(comment: "Currency fix", in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(unreachable) add", "ACM-415 failed(busy) update"])

    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    #expect(try stateLines(desk.review()).first == "ACM-412 leftOut -")
}

@Test func `a failure on a sent row that waits for nothing shows as in the tracker`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60).failure = .unreachable

    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
}

@Test func `an add whose answer was lost is failed with no answer, and goes again or, left out, is removed`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    // As sending stores an add that got no answer.
    try desk.sentPush("ACM-412", id: nil, minutes: 60, isUnknown: true).failure = .noAnswer
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(noAnswer) add"])

    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(noAnswer) remove"])
}

@Test func `the row starts at its first entry of the day, and at midnight for one from the day before`() throws {
    let desk = try ReviewDesk()
    try desk.entry(40, 60, on: issue412)
    try desk.entry(5, 25, on: issue412)
    // 23:00 to 01:00 on Prague's clock, across the start of nine's day.
    try desk.entry(-660, -540, on: issue415)

    #expect(try desk.row("ACM-412").start == at(5))
    let midnight = prague.startOfDay(for: nine)
    #expect(try desk.row("ACM-415").start == midnight)
    #expect(JiraTracker.jiraTime(midnight, in: prague.timeZone) == "2026-01-15T00:00:00.000+0100")
    #expect(try desk.row("ACM-415", day: at(-1440)).start == at(-660))
}

@Test func `the waiting count is today's rows to add, update or remove, failed ones included`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 150, on: issue398)
    try desk.entry(150, 170, on: issue436)
    try desk.entry(170, 200, on: nil)
    try desk.sentPush("ACM-415", id: "20001", minutes: 45)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    try desk.sentPush("ACM-436", id: nil, minutes: 0).failure = .unreachable
    try desk.row("ACM-398").keep(isLeftOut: true, in: desk.context)

    func count(at now: Date) throws -> Int {
        try TimeReview.waitingCount(in: desk.context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    }

    // ACM-412 to add, ACM-415 to update, ACM-398 to remove and ACM-436 failed.
    #expect(try count(at: at(600)) == 4)
    #expect(try count(at: at(600 + 1440)) == 0)
    #expect(try TimeReview.waitingCount(in: desk.context, now: at(600), calendar: prague) { _ in false } == 0)
}

@Test func `an add going out, or cut off by a quit, with no reason kept, reads to send`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: nil, minutes: 60, isUnknown: true)

    #expect(try stateLines(desk.review()) == ["ACM-412 toSend add"])
    #expect(try TimeReview.waitingCount(in: desk.context, now: at(600), calendar: prague, keepsTime: sampleKeepsTime)
        == 1)
}
