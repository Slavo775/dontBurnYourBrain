@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #204: what a meeting entry stores with its calendar's issue. The
// issue is ACM-100 in Acme's Web shop, on Acme's Jira, picked by its key
// alone. Acme's block runs Web shop on ACM-412 for two hours from nine,
// unless a test says otherwise.

/// ACM-100 in `issues`' Web shop, as the picker keeps it: its project and its key.
private func acm100(_ issues: IssueDesk) -> MeetingsIssue {
    MeetingsIssue(projectID: issues.webShop.id, key: "ACM-100")
}

/// Acme's Web shop on ACM-412, running for two hours from nine with no rhythm.
private func webShopRunning() throws -> IssueDesk {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 120, project: issues.webShop, issue: issue412, rhythm: .none, at: nine,
    )
    return issues
}

/// Makes `meeting`, which ran from 20 to 40 minutes after nine, meeting
/// entries on `path` in `workspace`, with `issue`. He was away for exactly its hours.
private func makeEntries(
    of meeting: CalendarEvent, in workspace: Workspace?, issue: MeetingsIssue?, on path: TakingPath,
    _ issues: IssueDesk,
) throws {
    switch path {
    case .take:
        try issues.engine.take(meeting, in: workspace?.id, issue: issue, at: at(50))
    case .timeAway:
        let away = try askedAway(issues.desk, since: 20, returnedAt: 40, by: .idle)
        try issues.engine.settle(away, as: .meeting, meeting: meeting, in: workspace?.id, issue: issue, at: at(41))
    }
}

// MARK: - Nothing running

@Test func `a meeting with nothing running becomes an entry in the calendar issue's project and issue`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: acm100(issues), at: at(50))

    let made = try #require(try entries(carrying: review, in: issues.context).first)
    try expectMade(from: review, count: 1, in: issues.context)
    #expect(made.block == nil)
    #expect(made.start == at(20))
    #expect(made.end == at(40))
    #expect(made.workspace == issues.desk.acme)
    #expect(made.project == issues.webShop)
    #expect(made.issueLink?.key == "ACM-100")
    #expect(made.issueLink?.trackerKind == .jira)
    #expect(made.issueLink?.trackerAccount == issues.jira)
}

@Test func `a meeting with nothing running and no calendar issue is as today: the workspace alone`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: nil, at: at(50))

    #expect(try entryOwners(issues.context) == ["meeting Acme - -"])
}

@Test func `the calendar issue sets the project and the issue at once, in a project with no tracker too`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40)
    let issue = MeetingsIssue(projectID: issues.mobileApp.id, key: "ACM-100")

    try issues.engine.take(review, in: issues.desk.acme.id, issue: issue, at: at(50))

    let made = try #require(try entries(issues.context).first)
    #expect(made.project == issues.mobileApp)
    #expect(made.issueLink?.key == "ACM-100")
    #expect(made.issueLink?.trackerKind == nil)
    #expect(made.issueLink?.trackerAccount == nil)
}

// MARK: - Inside a block

@Test(arguments: TakingPath.allCases, [false, true])
func `inside a block of the same workspace, only the meeting part takes the calendar's issue, if any`(
    path: TakingPath, hasIssue: Bool,
) throws {
    let issues = try webShopRunning()
    let review = meetingEvent(20, 40)

    try makeEntries(
        of: review, in: issues.desk.acme, issue: hasIssue ? acm100(issues) : nil, on: path, issues,
    )

    #expect(try pieces(issues.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    #expect(try entryOwners(issues.context) == [
        "work Acme Web shop ACM-412",
        "meeting Acme Web shop \(hasIssue ? "ACM-100" : "ACM-412")",
        "work Acme Web shop ACM-412",
    ])
    try expectMade(from: review, count: 1, in: issues.context)
    // The block keeps its own issue, with its title.
    #expect(try issues.block().issueLink?.issue == issue412)
    #expect(try issues.engine.isTaken(review))
    try expectIntervalsKeepRules(issues.context)
}

@Test(arguments: TakingPath.allCases)
func `inside a block of another workspace, the meeting part takes the calendar issue's workspace, project and issue`(
    path: TakingPath,
) throws {
    let issues = try IssueDesk()
    try issues.engine.start(issues.desk.globex, minutes: 120, rhythm: .none, at: nine)
    let review = meetingEvent(20, 40)

    try makeEntries(of: review, in: issues.desk.acme, issue: acm100(issues), on: path, issues)

    #expect(try entryOwners(issues.context) == [
        "work Globex - -", "meeting Acme Web shop ACM-100", "work Globex - -",
    ])
    let made = try #require(try entries(carrying: review, in: issues.context).first)
    #expect(made.block?.workspace == issues.desk.globex)
    #expect(try issues.engine.settle(at: at(50)).plannedEnd == at(120))
    try expectIntervalsKeepRules(issues.context)
}

@Test func `a meeting over a block's work and empty time gives every meeting piece the calendar's issue`() throws {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 10, project: issues.webShop, issue: issue412, rhythm: .none, at: at(30),
    )
    let review = meetingEvent(20, 50)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: acm100(issues), at: at(60))

    #expect(try entryOwners(issues.context) == [
        "meeting Acme Web shop ACM-100", "meeting Acme Web shop ACM-100", "meeting Acme Web shop ACM-100",
    ])
    #expect(try inBlock(issues.context) == [false, true, false])
}

// MARK: - When the calendar's issue cannot be used

/// Why a calendar's issue is not used for a meeting.
enum UnusableIssue: CaseIterable, Sendable {
    /// Its project was deleted.
    case projectGone
    /// Its project's time is not tracked any more.
    case untracked
    /// Its project is in another workspace than the one the meeting is logged in.
    case otherWorkspace
    /// It was picked with no project.
    case noProject
}

@Test(arguments: UnusableIssue.allCases)
func `a calendar issue that cannot be used falls back to today's rule`(reason: UnusableIssue) throws {
    let issues = try webShopRunning()
    let globexProject = Project(name: "Data platform", workspace: issues.desk.globex)
    issues.context.insert(globexProject)
    try issues.context.save()
    let projectID: UUID? = switch reason {
    case .projectGone: UUID()
    case .untracked: issues.mobileApp.id
    case .otherWorkspace: globexProject.id
    case .noProject: nil
    }
    if reason == .untracked {
        issues.mobileApp.isTimeTracked = false
        try issues.context.save()
    }
    let review = meetingEvent(20, 40)
    let empty = meetingEvent(130, 140, title: "Wrap-up")

    try issues.engine.take(
        review, in: issues.desk.acme.id, issue: MeetingsIssue(projectID: projectID, key: "ACM-100"), at: at(150),
    )
    try issues.engine.take(
        empty, in: issues.desk.acme.id, issue: MeetingsIssue(projectID: projectID, key: "ACM-100"), at: at(150),
    )

    #expect(try entryOwners(issues.context) == [
        "work Acme Web shop ACM-412", "meeting Acme Web shop ACM-412", "work Acme Web shop ACM-412",
        "meeting Acme - -",
    ])
}

// MARK: - The whole way: Settings, the month and the entry

@MainActor
@Test func `a November meeting logged in December goes to November's issue, and a December one to December's`(
) async throws {
    let issues = try IssueDesk()
    let calendars = try allowedConnection(localCalendarContext())
    try await calendars.reload()
    try calendars.setCounted(true, calendarID: acmeTeam)
    try calendars.setWorkspace(issues.desk.acme.id, calendarID: acmeTeam)
    try calendars.setMeetingsMode(.perMonth, calendarID: acmeTeam)
    let now = local(12, 2, 14)
    // Settings sets December.
    let ofDecember = MeetingsIssue(projectID: issues.webShop.id, key: "ACM-120")
    try calendars.setMeetingsIssue(ofDecember, calendarID: acmeTeam, at: now, calendar: prague)
    func add(_ meeting: CalendarEvent) -> (MeetingsIssue?) -> Void {
        { issue in
            #expect(throws: Never.self) {
                try issues.engine.take(meeting, in: issues.desk.acme.id, issue: issue, at: now)
            }
        }
    }

    // November has no issue yet, so the November meeting asks, naming December.
    let prompt = try #require(calendars.log(
        novemberWeekly, in: issues.desk.acme.id, calendar: prague, by: add(novemberWeekly),
    ))
    #expect(prompt.month == november)
    #expect(prompt.nearest?.issue == ofDecember)
    #expect(try entries(issues.context).isEmpty)
    let ofNovember = MeetingsIssue(projectID: issues.webShop.id, key: "ACM-100")
    try calendars.pick(ofNovember, on: prompt, then: add(novemberWeekly))
    #expect(calendars.log(decemberReview, in: issues.desk.acme.id, calendar: prague, by: add(decemberReview)) == nil)

    #expect(try entries(issues.context).map { "\($0.note) \($0.issueLink?.key ?? "-")" } == [
        "Acme weekly ACM-100", "Acme design review ACM-120",
    ])
    #expect(try entryOwners(issues.context) == ["meeting Acme Web shop ACM-100", "meeting Acme Web shop ACM-120"])

    // A later change of the setting changes no entry.
    try calendars.setMeetingsIssue(nil, calendarID: acmeTeam, at: now, calendar: prague)
    try calendars.setWorkspace(issues.desk.globex.id, calendarID: acmeTeam)
    #expect(try entryOwners(issues.context) == ["meeting Acme Web shop ACM-100", "meeting Acme Web shop ACM-120"])
}

// MARK: - Time review and the issue's title

@Test func `a meeting counts in its issue's row in Time review, with its part as the row's meetings`() throws {
    let review = try ReviewDesk()
    try review.entry(0, 60, on: issue412)
    let standUp = meetingEvent(70, 100, title: "Stand-up")
    try review.issues.engine.take(
        standUp, in: review.acme.id, issue: MeetingsIssue(projectID: review.webShop.id, key: issue412.key),
        at: at(110),
    )
    try review.entry(110, 125, on: issue415)

    let row = try review.row(issue412.key)
    #expect(row.time.tracked == wholeMinutes(90))
    #expect(row.meetings == wholeMinutes(30))
    #expect(try review.row(issue415.key).meetings == nil)
    #expect(try reviewLines(review.review()) == ["Web shop ACM-412 90/0 → 90", "Web shop ACM-415 15/0 → 15"])
}

@Test func `a meetings issue kept by key alone takes its project's title, in the entry, Time review and History`(
) throws {
    let review = try ReviewDesk()
    try review.entry(0, 60, on: issue412)
    // The calendar keeps only the key, and the meeting is the latest entry on ACM-412.
    let standUp = meetingEvent(70, 100, title: "Stand-up")
    try review.issues.engine.take(
        standUp, in: review.acme.id, issue: MeetingsIssue(projectID: review.webShop.id, key: issue412.key),
        at: at(110),
    )

    let made = try #require(try entries(carrying: standUp, in: review.context).first)
    #expect(made.issueLink?.title == issue412.title)
    #expect(made.issueLink?.webAddress == issue412.webAddress?.absoluteString)
    #expect(review.webShop.recentIssues().first == issue412)
    #expect(try review.row(issue412.key).issue?.title == issue412.title)
    let first = try #require(try entries(review.context).first)
    #expect(first.issueLink?.title == issue412.title)
    let totals = try RangeTotals(
        HistoryRange(.week, containing: nine, calendar: prague), in: review.context, now: at(600), calendar: prague,
    )
    let issue = try #require(totals.totals.first?.projects.first?.issues.first { $0.key == issue412.key })
    #expect(issue.title == issue412.title)
}

@Test func `a meetings issue no entry of its project names with a title is logged by its key alone`() throws {
    let issues = try IssueDesk()
    try issues.webShopEntry(0, 10, on: issue412)
    let review = meetingEvent(20, 40)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: acm100(issues), at: at(50))

    let made = try #require(try entries(carrying: review, in: issues.context).first)
    #expect(made.issueLink?.key == "ACM-100")
    #expect(made.issueLink?.title == "")
    #expect(made.issueLink?.webAddress == nil)
    #expect(issues.webShop.recentIssues().map(\.title) == ["", issue412.title])
}
