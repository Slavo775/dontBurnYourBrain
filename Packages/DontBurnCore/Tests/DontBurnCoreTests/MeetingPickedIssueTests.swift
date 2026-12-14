@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #205's review, folded into card #206: an issue picked with "Another
// issue…" that its project never logged keeps its title, and which row L
// opens on an added meeting is chosen in `DayList`. Times are minutes after
// nine on Thursday 15 January 2026. Every title is invented.

/// `ACM-447` in Acme's Jira, which no sample entry names, with its long title.
private let issue447 = SampleData.otherIssues[2]

/// `ACM-436` in Acme's Jira, which no sample entry names.
private let issue436 = SampleData.otherIssues[0]

/// The one entry that carries `meeting`'s key.
private func madeEntry(_ meeting: CalendarEvent, in context: ModelContext) throws -> TimeEntry {
    let made = try entries(carrying: meeting, in: context)
    try #require(made.count == 1)
    return try #require(made.first)
}

@Test func `an issue picked for a key its project never logged keeps its title and address`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40, title: "Design review")
    #expect(issues.webShop.titledIssue(key: issue447.key) == nil)

    try issues.engine.take(
        review, in: issues.desk.acme.id, issue: MeetingsIssue(projectID: issues.webShop.id, picked: issue447),
        at: at(50),
    )

    let link = try #require(try madeEntry(review, in: issues.context).issueLink)
    #expect(link.key == "ACM-447")
    #expect(link.title == issue447.title)
    #expect(link.webAddress == issue447.webAddress?.absoluteString)
}

@Test func `an issue named by its key alone, which its project never logged, still has no title`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40, title: "Design review")

    try issues.engine.take(
        review, in: issues.desk.acme.id, issue: MeetingsIssue(projectID: issues.webShop.id, key: "ACM-447"),
        at: at(50),
    )

    let link = try #require(try madeEntry(review, in: issues.context).issueLink)
    #expect(link.key == "ACM-447")
    #expect(link.title.isEmpty)
}

@Test func `the title the project's entries know for a key wins over the one it was picked with`() throws {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 30, project: issues.webShop, issue: issue412, rhythm: .none, at: nine,
    )
    try issues.engine.end(at: at(10))
    let review = meetingEvent(20, 40, title: "Design review")
    let stale = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "A title from an older list")

    try issues.engine.take(
        review, in: issues.desk.acme.id, issue: MeetingsIssue(projectID: issues.webShop.id, picked: stale),
        at: at(50),
    )

    #expect(try madeEntry(review, in: issues.context).issueLink?.title == issue412.title)
}

@Test func `a picked issue keeps its key and the issue itself, and one named by its key keeps none`() {
    let projectID = UUID()

    #expect(MeetingsIssue(projectID: projectID, picked: issue447).key == "ACM-447")
    #expect(MeetingsIssue(projectID: projectID, picked: issue447).picked == issue447)
    #expect(MeetingsIssue(projectID: projectID, key: "ACM-447").picked == nil)
}

// MARK: - L in the day's list

/// The one row of `list` that shows the meeting titled `title`.
private func meetingRow(_ list: DayList, _ title: String) throws -> DayList.Row {
    let found = list.rows.filter { row in
        guard case let .item(item) = row.kind, case let .meeting(meeting) = item.kind else { return false }
        return meeting.title == title
    }
    try #require(found.count == 1, "\(rowLines(of: list))")
    return try #require(found.first)
}

@Test func `l opens an entry's row, an added meeting's first piece's row, and nothing on any other row`() throws {
    let desk = try ReviewDesk()
    let work = try desk.entry(0, 15, on: issue412)
    let weekly = meetingEvent(30, 60, title: "Acme weekly", key: "acme-weekly")
    let review = meetingEvent(120, 150, title: "Design review", key: "acme-review")
    try desk.issues.engine.take(
        weekly, in: desk.acme.id, issue: MeetingsIssue(projectID: desk.webShop.id, picked: issue436), at: at(600),
    )
    let list = try plannedList(desk.issues.desk, [weekly, review], on: nine, at: at(600))
    let timeReview = try desk.review()
    let piece = try madeEntry(weekly, in: desk.context)
    let workRow = try #require(list.rows.first { list.entryToLog(on: $0.id) === work })
    let pieceRow = try #require(list.rows.first { list.entryToLog(on: $0.id) === piece })

    #expect(list.log(on: workRow.id, in: timeReview)?.issueKey == "ACM-412")
    #expect(list.log(on: workRow.id, in: timeReview) == timeReview.entryLog(for: work))
    #expect(list.log(on: pieceRow.id, in: timeReview)?.issueKey == "ACM-436")
    let onMeeting = try list.log(on: meetingRow(list, "Acme weekly").id, in: timeReview)
    #expect(onMeeting == timeReview.meetingLogs(for: weekly).first)
    #expect(onMeeting?.row == TimeReview.RowID(projectID: desk.webShop.id, issueKey: "ACM-436"))

    #expect(try list.log(on: meetingRow(list, "Design review").id, in: timeReview) == nil)
    #expect(list.log(on: nil, in: timeReview) == nil)
    #expect(list.log(on: "no such row", in: timeReview) == nil)
}
