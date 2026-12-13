@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #179: what the day view asks of the shown day's review. The line under
// the day's heading, "Log to KEY…" and the "logged" mark of each entry, Time
// review narrowed to one entry's row, and where that row goes on a relink. On
// card #110's review desk, Acme's step of 15 minutes, unless a test says otherwise.

/// `ACM-436`, a Web shop issue the sample Jira finds only by its key.
private let issue436 = SampleData.otherIssues[0]

private extension ReviewDesk {
    /// The row of Web shop's `key`, or of its time without an issue with `nil`.
    func rowID(_ key: String?) -> TimeReview.RowID {
        TimeReview.RowID(projectID: webShop.id, issueKey: key)
    }

    /// What the review of the day of `day`, nine unless said, offers `entry`,
    /// as `key logged` or `key not logged`, or `none`.
    func logLine(_ entry: TimeEntry, day: Date = nine) throws -> String {
        guard let log = try review(day: day).entryLog(for: entry) else { return "none" }
        #expect(log.row.issueKey == log.issueKey)
        return "\(log.issueKey) \(log.isLogged ? "logged" : "not logged")"
    }
}

// MARK: - The line under the day's heading

@Test func `a day with no review rows has no line, nor with no tracker that keeps time`() throws {
    let desk = try ReviewDesk()
    #expect(try desk.review().dayLine == nil)

    try desk.entry(0, 60, on: issue412)
    let noneKeepsTime = try TimeReview(day: nine, in: desk.context, now: at(600), calendar: prague) { _ in false }
    #expect(noneKeepsTime.dayLine == nil)
    #expect(try desk.review().dayLine == .toSend(wholeMinutes(60)))
}

@Test func `time to send is what goes to the tracker for the rows to add, a failed add included`() throws {
    let desk = try ReviewDesk()
    // 0:50 going as 0:45, to add.
    try desk.entry(0, 50, on: issue412)
    // 0:20 going as 0:15, whose add failed.
    try desk.entry(60, 80, on: issue436)
    try desk.sentPush("ACM-436", id: nil, minutes: 0).failure = .unreachable
    // Sent as it is, to update, and with no issue: none of them adds.
    try desk.entry(90, 150, on: issue415)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)
    try desk.entry(160, 190, on: issue398)
    try desk.sentPush("ACM-398", id: "20002", minutes: 15)
    try desk.entry(200, 230, on: nil)
    #expect(try stateLines(desk.review()) == [
        "ACM-398 changed(trackerSeconds: 900) update", "ACM-412 toSend add", "ACM-415 sent -",
        "ACM-436 failed(unreachable) add", "- noIssue -",
    ])

    #expect(try desk.review().dayLine == .toSend(wholeMinutes(45 + 15)))

    // His own number, not the rounded one.
    try desk.row("ACM-412").keep(wholeMinutes(75), in: desk.context)
    #expect(try desk.review().dayLine == .toSend(wholeMinutes(75 + 15)))
}

@Test func `with no add waiting, the line counts the updates and removals that wait`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 180, on: issue398)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)
    try desk.sentPush("ACM-398", id: "20002", minutes: 60)
    #expect(try desk.review().dayLine == .logged)

    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    #expect(try desk.review().dayLine == .toChange(1))

    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)
    #expect(try stateLines(desk.review()) == [
        "ACM-398 sent -", "ACM-412 changed(trackerSeconds: 3600) update", "ACM-415 toRemove remove",
    ])
    #expect(try desk.review().dayLine == .toChange(2))

    // An add that waits goes first, whatever else waits.
    try desk.entry(200, 230, on: issue436)
    #expect(try desk.review().dayLine == .toSend(wholeMinutes(30)))
}

@Test func `logged once nothing waits and a row is in the tracker, whatever the rows that never send`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    try desk.entry(60, 90, on: nil)
    try desk.entry(90, 120, on: issue415)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)

    #expect(try stateLines(desk.review()) == ["ACM-412 sent -", "ACM-415 leftOut -", "- noIssue -"])
    #expect(try desk.review().dayLine == .logged)
}

@Test func `open when nothing waits and nothing is in the tracker: no issue, left out or 0:00`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: nil)
    try desk.entry(30, 80, on: issue412)
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    // 0:05 going as 0:00.
    try desk.entry(80, 85, on: issue415)
    try desk.entry(85, 145, on: issue398)
    try desk.row("ACM-398").keep(0, in: desk.context)

    #expect(try stateLines(desk.review()) == [
        "ACM-398 nothingToSend -", "ACM-412 leftOut -", "ACM-415 nothingToSend -", "- noIssue -",
    ])
    #expect(try desk.review().dayLine == .open)
}

@Test func `the sample review day says its 1:45 to send, and only its sent issue's entries are logged`() throws {
    let sample = try SampleDay()
    let tuesday = local(1, 13)
    let review = try TimeReview(
        day: tuesday, in: sample.context, now: sample.now, calendar: prague, keepsTime: sampleKeepsTime,
    )
    #expect(stateLines(review) == [
        "ACM-398 changed(trackerSeconds: 1800) update", "ACM-412 toSend add", "ACM-415 sent -",
        "ACM-436 failed(unreachable) add", "- noIssue -",
    ])

    // ACM-412's 1:30 and ACM-436's 0:15.
    #expect(review.dayLine == .toSend(wholeMinutes(105)))
    let log = try DayLog(day: tuesday, in: sample.context, now: sample.now, calendar: prague)
    let lines = Set(log.items.map { item in
        review.entryLog(for: item.entry).map { "\($0.issueKey) \($0.isLogged ? "logged" : "not logged")" } ?? "none"
    })
    #expect(lines == [
        "ACM-398 not logged", "ACM-412 not logged", "ACM-415 logged", "ACM-436 not logged", "none",
    ])
}

// MARK: - An entry's "Log to KEY…" and "logged"

@Test func `a sent entry is logged while its row is in the tracker as it is here`() throws {
    let desk = try ReviewDesk()
    let entry = try desk.entry(0, 60, on: issue412)
    #expect(try desk.review().entryLog(for: entry) == TimeReview.EntryLog(
        row: desk.rowID("ACM-412"), issueKey: "ACM-412", isLogged: false,
    ))

    try desk.sentPush("ACM-412", id: "20003", minutes: 60)

    #expect(try desk.review().entryLog(for: entry) == TimeReview.EntryLog(
        row: desk.rowID("ACM-412"), issueKey: "ACM-412", isLogged: true,
    ))
}

@Test func `a new entry that changes the issue's rounded time unmarks the sent ones, and is offered too`() throws {
    let desk = try ReviewDesk()
    let sent = try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)

    // 1:30 going as 1:30, where 1:00 was sent.
    let later = try desk.entry(70, 100, on: issue412)

    #expect(try stateLines(desk.review()) == ["ACM-412 changed(trackerSeconds: 3600) update"])
    #expect(try desk.logLine(sent) == "ACM-412 not logged")
    #expect(try desk.logLine(later) == "ACM-412 not logged")
    #expect(try desk.review().dayLine == .toChange(1))
}

@Test func `a new entry that the rounding absorbs keeps every entry of the issue logged`() throws {
    let desk = try ReviewDesk()
    let sent = try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)

    // 1:05 still going as 1:00.
    let later = try desk.entry(70, 75, on: issue412)

    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
    #expect(try desk.logLine(sent) == "ACM-412 logged")
    #expect(try desk.logLine(later) == "ACM-412 logged")
    #expect(try desk.review().dayLine == .logged)
}

@Test func `a sent entry left out or set to 0:00 since, failed, or whose account is gone is not logged`() throws {
    let desk = try ReviewDesk()
    let leftOut = try desk.entry(0, 60, on: issue412)
    let zero = try desk.entry(60, 120, on: issue415)
    let failed = try desk.entry(120, 180, on: issue398)
    let failedAdd = try desk.entry(180, 240, on: issue436)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)
    try desk.sentPush("ACM-398", id: "20002", minutes: 60).failure = .busy
    try desk.sentPush("ACM-436", id: nil, minutes: 0).failure = .unreachable
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    try desk.row("ACM-415").keep(0, in: desk.context)
    try desk.row("ACM-398").keep(comment: "Checklist", in: desk.context)

    #expect(try stateLines(desk.review()) == [
        "ACM-398 failed(busy) update", "ACM-412 toRemove remove", "ACM-415 toRemove remove",
        "ACM-436 failed(unreachable) add",
    ])
    for entry in [leftOut, zero, failed, failedAdd] {
        #expect(try desk.logLine(entry).hasSuffix(" not logged"))
    }

    let gone = try ReviewDesk()
    let entry = try gone.entry(0, 60, on: issue412)
    try gone.sentPush("ACM-412", id: "20003", minutes: 60).trackerAccountID = UUID()
    #expect(try stateLines(gone.review()) == ["ACM-412 accountGone -"])
    #expect(try gone.logLine(entry) == "ACM-412 not logged")
}

@Test func `an entry across midnight is judged by the review of each day it is shown on`() throws {
    let desk = try ReviewDesk()
    // 23:00 to 1:00 on Prague's clock, across the start of nine's day.
    let entry = try desk.entry(-660, -540, on: issue415)
    // Only nine's hour is sent.
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)

    #expect(try desk.logLine(entry) == "ACM-415 logged")
    #expect(try desk.logLine(entry, day: at(-1440)) == "ACM-415 not logged")
    #expect(try desk.review(day: at(-1440)).dayLine == .toSend(wholeMinutes(60)))
}

@Test func `an entry with no issue, in a Trello project, with no tracker or untracked is offered nothing`() throws {
    let desk = try ReviewDesk()
    let personal = desk.issues.desk.personal
    let noIssue = try desk.entry(0, 60, on: nil)
    let trello = try insert(desk.context, personal, at(60), at(120), project: desk.sideProject)
    try trello.link(fitting: card31)
    let noTracker = try insert(desk.context, desk.issues.desk.globex, at(120), at(180), project: desk.dataPlatform)
    let untracked = try insert(desk.context, personal, at(180), at(240), project: desk.issues.reading)
    let noProject = try insert(desk.context, desk.acme, at(240), at(300))
    try desk.context.save()
    #expect(trello.issueLink?.key == "#31")

    #expect(try reviewLines(desk.review()) == ["Web shop - 60/0 → 60"])
    for entry in [noIssue, trello, noTracker, untracked, noProject] {
        #expect(try desk.logLine(entry) == "none")
    }
}

@Test func `time accepted from a proposal is no entry, so only the entries' rows are offered`() throws {
    let desk = try ReviewDesk()
    let entry = try desk.entry(0, 60, on: issue412)
    let accepted = AcceptedProposal(day: prague.startOfDay(for: nine), projectID: desk.webShop.id, issueKey: "ACM-436")
    accepted.minutes = 30
    accepted.start = at(100)
    desk.context.insert(accepted)
    try desk.context.save()

    let review = try desk.review()
    #expect(reviewLines(review) == ["Web shop ACM-412 60/0 → 60", "Web shop ACM-436 0/0 → 30"])
    #expect(try desk.logLine(entry) == "ACM-412 not logged")
    let offered = try entries(desk.context).compactMap { review.entryLog(for: $0)?.issueKey }
    #expect(offered == ["ACM-412"])
    // Its time still waits to be sent with the day.
    #expect(review.dayLine == .toSend(wholeMinutes(90)))
}

@Test func `an added meeting's entry is offered Log to on its block's issue, and only its meeting a step`() throws {
    let desk = try ReviewDesk()
    let engine = desk.issues.engine
    let review = meetingEvent(20, 40)
    try engine.start(desk.acme, minutes: 60, project: desk.webShop, issue: issue412, rhythm: .none, at: nine)
    try engine.take(review, in: desk.acme.id, at: at(50))
    try engine.end(at: at(55))
    let choices = desk.issues.desk.calendars
    let timeline = try DayTimeline(
        day: nine, entries: DayLog(day: nine, in: desk.context, now: at(70), calendar: prague).items,
        meetings: MeetingDay(nine, in: prague, events: [review], choices: choices), choices: choices,
        in: desk.context, now: at(70), calendar: prague,
    )

    // The day view draws a meeting's menu from its offer and an entry's from its log, so no item has both.
    let lines = try timeline.items.map { item in
        switch item.kind {
        case let .meeting(meeting):
            "meeting \(meeting.title): \(item.offer.map(offerLine) ?? "none")"
        case let .entry(entry):
            try "\(entry.entry.kind) \(item.offer == nil ? "no step" : "a step"): \(desk.logLine(entry.entry))"
        case .runningBlock:
            "running"
        }
    }
    #expect(lines == [
        "work no step: ACM-412 not logged",
        "meeting Design review: remove - [] added",
        "meeting no step: ACM-412 not logged",
        "work no step: ACM-412 not logged",
    ])
}

// MARK: - Time review narrowed to one row

@Test func `narrowed to a row, the review holds only it, under its workspace and project, and totals it`() throws {
    let desk = try ReviewDesk()
    let platform = Project(name: "Platform", workspace: desk.issues.desk.globex)
    platform.trackerAccount = desk.issues.jira
    desk.context.insert(platform)
    try desk.entry(0, 50, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 150, on: nil)
    try insert(desk.context, desk.issues.desk.globex, at(150), at(200), project: platform)
    let whole = try desk.review()
    #expect(reviewLines(whole) == [
        "Web shop ACM-412 50/0 → 45", "Web shop ACM-415 60/0 → 60", "Web shop - 30/0 → 30", "Platform - 50/0 → 45",
    ])

    let narrowed = whole.narrowed(to: desk.rowID("ACM-412"))

    #expect(narrowed.day == whole.day)
    #expect(narrowed.workspaces.map(\.workspace.name) == ["Acme"])
    #expect(narrowed.workspaces.flatMap(\.projects).map(\.project.name) == ["Web shop"])
    #expect(reviewLines(narrowed) == ["Web shop ACM-412 50/0 → 45"])
    #expect(narrowed.tracked == wholeMinutes(50))
    #expect(narrowed.toSend == wholeMinutes(45))
    #expect(narrowed.dayLine == .toSend(wholeMinutes(45)))
    #expect(reviewLines(whole.narrowed(to: desk.rowID(nil))) == ["Web shop - 30/0 → 30"])
}

@Test func `narrowed to a row the day does not have, the review has no rows`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)

    let narrowed = try desk.review().narrowed(to: desk.rowID("ACM-415"))

    #expect(narrowed.workspaces.isEmpty)
    #expect(narrowed.rows.isEmpty)
    #expect(narrowed.toSend == 0)
    #expect(narrowed.dayLine == nil)
    let elsewhere = TimeReview.RowID(projectID: desk.dataPlatform.id, issueKey: "ACM-412")
    #expect(try desk.review().narrowed(to: elsewhere).rows.isEmpty)
}

@Test func `a relinked row is found under its new key in the same project, and none with no issue`() throws {
    let desk = try ReviewDesk()
    let id = desk.rowID("ACM-412")

    #expect(id.relinked(to: issue415) == desk.rowID("ACM-415"))
    #expect(id.relinked(to: nil) == desk.rowID(nil))
    #expect(desk.rowID(nil).relinked(to: issue412) == id)
}

@Test func `a review narrowed to a row follows it when it is relinked, merged into another row too`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 90, on: issue398)
    try desk.entry(90, 120, on: nil)
    let id = desk.rowID("ACM-412")

    try desk.row("ACM-412").relink(to: issue415, in: desk.context, at: at(600))
    let moved = id.relinked(to: issue415)

    #expect(try desk.review().narrowed(to: id).rows.isEmpty)
    #expect(try reviewLines(desk.review().narrowed(to: moved)) == ["Web shop ACM-415 60/0 → 60"])

    try desk.row("ACM-415").relink(to: issue398, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review().narrowed(to: moved.relinked(to: issue398))) == [
        "Web shop ACM-398 90/0 → 90",
    ])
}
