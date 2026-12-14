@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #205: a meeting's note goes to the tracker only as the comment a Time
// review row offers, which he sees and can change before sending, and an
// added meeting offers "Log to KEY…" for each row its entries lie in, on the
// timeline and with L in the list.

private let issue436 = SampleData.otherIssues[0]

private extension ReviewDesk {
    /// A piece of `meeting` from `start` to `end` minutes after nine, on `issue`, as Add makes it.
    @discardableResult
    func meetingPiece(
        _ start: Double, _ end: Double, on issue: DontBurnCore.Issue?, of meeting: CalendarEvent,
    ) throws -> TimeEntry {
        let piece = try entry(start, end, on: issue, kind: .meeting, note: meeting.title)
        piece.source = .calendar
        piece.calendarEventKey = meeting.key
        try context.save()
        return piece
    }

    func logLines(for meeting: CalendarEvent) throws -> [String] {
        try review().meetingLogs(for: meeting).map { log in
            #expect(log.row == TimeReview.RowID(projectID: webShop.id, issueKey: log.issueKey))
            return "\(log.issueKey) \(log.isLogged ? "logged" : "not logged")"
        }
    }
}

// MARK: - The comment a row offers

@Test func `a row offers its work and meeting notes by their starts, joined by semicolons`() throws {
    let desk = try ReviewDesk()
    try desk.entry(120, 150, on: issue412, kind: .meeting, note: "Refinement")
    try desk.entry(0, 30, on: issue412, note: "Checkout fix")
    try desk.meetingPiece(30, 60, on: issue412, of: meetingEvent(30, 60, title: "Acme weekly"))

    #expect(try desk.row("ACM-412").comment == "Checkout fix; Acme weekly; Refinement")
}

@Test func `a meeting's note shows once however often it repeats, and a break's note never`() throws {
    let desk = try ReviewDesk()
    try desk.meetingPiece(0, 30, on: issue412, of: meetingEvent(0, 30, title: "Acme weekly"))
    try desk.entry(30, 40, on: issue412, kind: .break, note: "Coffee")
    try desk.entry(40, 60, on: issue412, note: "Checkout fix")
    try desk.meetingPiece(60, 90, on: issue412, of: meetingEvent(60, 90, title: "Acme weekly", key: "next week"))
    try desk.entry(90, 100, on: issue412, kind: .meeting, note: "  Acme\nweekly ")

    #expect(try desk.row("ACM-412").comment == "Acme weekly; Checkout fix")
}

@Test func `a row that holds a worklog is offered no meeting note`() throws {
    let desk = try ReviewDesk()
    try desk.meetingPiece(0, 30, on: issue412, of: meetingEvent(0, 30, title: "Acme weekly"))
    try desk.sentPush("ACM-412", id: "30001", minutes: 30)

    #expect(try desk.row("ACM-412").comment == "")
}

// MARK: - Log to on a meeting

@Test func `an added meeting offers its row, and one split across two rows offers each, first piece first`() throws {
    let desk = try ReviewDesk()
    let weekly = meetingEvent(0, 30, title: "Acme weekly", key: "acme-weekly")
    let review = meetingEvent(60, 120, title: "Acme design review", key: "acme-review")
    try desk.meetingPiece(0, 30, on: issue412, of: weekly)
    try desk.meetingPiece(90, 120, on: issue412, of: review)
    try desk.meetingPiece(60, 90, on: issue436, of: review)

    #expect(try desk.logLines(for: weekly) == ["ACM-412 not logged"])
    // The rows come by key, ACM-412 first, but the review's first piece lies in ACM-436.
    #expect(try desk.review().rows.map { $0.issue?.key } == ["ACM-412", "ACM-436"])
    #expect(try desk.logLines(for: review) == ["ACM-436 not logged", "ACM-412 not logged"])
}

@Test func `a meeting added over two blocks with different issues offers each block's row, by the pieces' starts`(
) throws {
    let desk = try ReviewDesk()
    let issues = desk.issues
    try issues.engine.start(
        issues.desk.acme, minutes: 30, project: issues.webShop, issue: issue415, rhythm: .none, at: nine,
    )
    try issues.engine.start(
        issues.desk.acme, minutes: 60, project: issues.webShop, issue: issue412, rhythm: .none, at: at(30),
    )
    let review = meetingEvent(20, 40, title: "Acme design review", key: "acme-review")

    try issues.engine.take(review, in: issues.desk.acme.id, at: at(100))

    #expect(try desk.logLines(for: review) == ["ACM-415 not logged", "ACM-412 not logged"])
}

@Test func `a meeting's log says whether its row is in the tracker as it is here`() throws {
    let desk = try ReviewDesk()
    let weekly = meetingEvent(0, 30, title: "Acme weekly", key: "acme-weekly")
    try desk.meetingPiece(0, 30, on: issue412, of: weekly)
    try desk.sentPush("ACM-412", id: "30001", minutes: 30)

    #expect(try desk.logLines(for: weekly) == ["ACM-412 logged"])
}

@Test func `a meeting offers no log before it is added, for a piece with no issue, or with no key`() throws {
    let desk = try ReviewDesk()
    let weekly = meetingEvent(0, 30, title: "Acme weekly", key: "acme-weekly")
    #expect(try desk.review().meetingLogs(for: weekly).isEmpty)

    try desk.meetingPiece(0, 30, on: nil, of: weekly)
    #expect(try desk.review().rows.map { $0.issue?.key } == [nil])
    #expect(try desk.review().meetingLogs(for: weekly).isEmpty)

    let keyless = meetingEvent(30, 60, title: "", key: "")
    try desk.meetingPiece(30, 60, on: issue412, of: keyless)
    #expect(keyless.key.isEmpty)
    #expect(try desk.review().meetingLogs(for: keyless).isEmpty)
}

// MARK: - L in the list

/// The one row of `list` that shows the meeting `title`.
private func meetingRow(_ list: DayList, _ title: String) throws -> DayList.Row {
    let found = list.rows.filter { row in
        guard case let .item(item) = row.kind, case let .meeting(meeting) = item.kind else { return false }
        return meeting.title == title
    }
    try #require(found.count == 1, "\(rowLines(of: list))")
    return try #require(found.first)
}

@Test func `l on a meeting's row asks to log that meeting, and on no other row nor with no row chosen`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let weekly = try meetingRow(list, "Acme weekly")

    #expect(list.meetingToLog(on: weekly.id) == events[0])
    for row in list.rows where row.id != weekly.id {
        #expect(list.meetingToLog(on: row.id) == nil, "\(ListSpan(row.kind, row.start, row.end).line)")
    }
    #expect(list.meetingToLog(on: nil) == nil)
    #expect(list.meetingToLog(on: "no such row") == nil)

    let past = try pastList(desk, events)
    #expect(try past.meetingToLog(on: meetingRow(past, "Acme weekly").id) == events[0])
}

@Test func `once added, l asks for the meeting on its row and for the entry on the entry's row`() throws {
    let (desk, events) = try busyMonday()
    try desk.engine.take(events[0], in: desk.acme.id, at: monday(12))
    let list = try plannedList(desk, events)
    let made = try #require(try entries(carrying: events[0], in: desk.context).first)
    let entryRow = try #require(list.rows.first { list.entryToLog(on: $0.id) === made })

    #expect(try list.meetingToLog(on: meetingRow(list, "Acme weekly").id) == events[0])
    #expect(list.meetingToLog(on: entryRow.id) == nil)
    #expect(try list.entryToLog(on: meetingRow(list, "Acme weekly").id) == nil)
}
