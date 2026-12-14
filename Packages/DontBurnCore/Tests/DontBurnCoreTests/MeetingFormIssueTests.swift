@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #205: the issue the form "Add as meeting" opens with, in each mode of
// card #204's "Log meetings to", and "Another issue…", which gives every
// meeting entry the pick and leaves the calendar's issue as it is. The
// meeting lies 20 to 40 minutes after ``nine``, so in January 2026 on
// Prague's clock, and is added at 50.

private let january = YearMonth(nine, in: prague)

/// `key` in Web shop, or in `project`, as a calendar or the form names it.
private func named(_ key: String, in project: Project) -> MeetingsIssue {
    MeetingsIssue(projectID: project.id, key: key)
}

/// What the form preselects for `meeting` in Acme, or `workspace`, at 50,
/// as `key project`, or `none`.
private func preselected(
    _ meeting: CalendarEvent, _ issues: IssueDesk, calendarIssue: MeetingsIssue?, isShown: Bool = true,
    in workspace: Workspace? = nil,
) throws -> String {
    let link = try issues.engine.preselectedIssue(
        for: meeting, in: (workspace ?? issues.desk.acme).id, calendarIssue: calendarIssue, isShown: isShown,
        at: at(50),
    )
    return link.map { "\($0.issue.key) \($0.project.name)" } ?? "none"
}

/// Acme on Web shop from `start` for `minutes`, with `issue`, ending whatever runs.
private func webShopBlock(
    _ issues: IssueDesk, from start: Double, minutes: Int = 120, on issue: DontBurnCore.Issue? = issue412,
) throws {
    try issues.engine.start(
        issues.desk.acme, minutes: minutes, project: issues.webShop, issue: issue, rhythm: .none, at: at(start),
    )
}

/// What Add passes on for the preselected issue, as `MeetingFormSheet` does.
private func added(_ link: MeetingsLink?) -> MeetingsIssue? {
    link.map { MeetingsIssue(projectID: $0.project.id, key: $0.issue.key) }
}

/// The Acme team connection, counted for Acme in `mode`, with its choices in a local store in memory.
@MainActor
private func acmeTeam(_ mode: MeetingsIssueMode, for issues: IssueDesk) async throws -> CalendarConnection {
    let calendars = try allowedConnection(localCalendarContext())
    try await calendars.reload()
    try calendars.setCounted(true, calendarID: acmeTeam)
    try calendars.setWorkspace(issues.desk.acme.id, calendarID: acmeTeam)
    try calendars.setMeetingsMode(mode, calendarID: acmeTeam)
    return calendars
}

// MARK: - The preselected issue in each mode

@Test(arguments: [false, true])
func `in One issue the form opens on the calendar's issue, over the issue of a block it lies in`(inBlock: Bool) throws {
    let issues = try IssueDesk()
    if inBlock {
        try webShopBlock(issues, from: 0)
    }
    let review = meetingEvent(20, 40)
    let choices = acmeTeamChoices(.oneIssue, issue: named("ACM-100", in: issues.webShop), in: issues.desk.acme.id)

    let step = choices.step(logging: review, in: issues.desk.acme.id, calendar: prague)

    #expect(step == .log(named("ACM-100", in: issues.webShop)))
    #expect(try preselected(review, issues, calendarIssue: named("ACM-100", in: issues.webShop)) == "ACM-100 Web shop")
}

@Test func `in An issue per month with the month set the form opens on that month's issue`() throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0)
    let review = meetingEvent(20, 40)
    let choices = acmeTeamChoices(
        .perMonth, issue: named("ACM-1", in: issues.webShop),
        months: [january: named("ACM-120", in: issues.mobileApp)], in: issues.desk.acme.id,
    )

    #expect(choices.step(logging: review, in: issues.desk.acme.id, calendar: prague)
        == .log(named("ACM-120", in: issues.mobileApp)))
    #expect(try preselected(review, issues, calendarIssue: named("ACM-120", in: issues.mobileApp))
        == "ACM-120 Mobile app")
}

@MainActor
@Test func `in An issue per month with the month unset it asks first, then opens on the pick, which Cancel keeps`(
) async throws {
    let issues = try IssueDesk()
    let calendars = try await acmeTeam(.perMonth, for: issues)
    let review = meetingEvent(20, 40)
    var opened: [MeetingsIssue?] = []

    let prompt = try #require(calendars.log(review, in: issues.desk.acme.id, calendar: prague) { opened.append($0) })
    #expect(prompt.month == january)
    #expect(prompt.nearest == nil)
    #expect(opened.isEmpty)

    try calendars.pick(named("ACM-120", in: issues.webShop), on: prompt) { opened.append($0) }

    #expect(opened == [named("ACM-120", in: issues.webShop)])
    #expect(try preselected(review, issues, calendarIssue: opened.first ?? nil) == "ACM-120 Web shop")
    // Cancel on the form adds nothing, and the month keeps its issue, so the next add opens the form at once.
    #expect(try entries(issues.context).isEmpty)
    #expect(calendars.choices.step(logging: review, in: issues.desk.acme.id, calendar: prague)
        == .log(named("ACM-120", in: issues.webShop)))
}

@Test func `in Ask each time with nothing running the form has no issue, and Add gives the workspace alone`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40)
    let choices = acmeTeamChoices(.askEachTime, issue: named("ACM-100", in: issues.webShop), in: issues.desk.acme.id)
    #expect(choices.step(logging: review, in: issues.desk.acme.id, calendar: prague) == .log(nil))

    #expect(try preselected(review, issues, calendarIssue: nil) == "none")

    try issues.engine.take(review, in: issues.desk.acme.id, issue: nil, at: at(50))
    #expect(try entryOwners(issues.context) == ["meeting Acme - -"])
}

@Test func `in Ask each time inside Acme blocks sharing one issue the form opens on it, and every piece gets it`(
) throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0, minutes: 30)
    try webShopBlock(issues, from: 30)
    let review = meetingEvent(20, 40)

    let link = try issues.engine.preselectedIssue(
        for: review, in: issues.desk.acme.id, calendarIssue: nil, isShown: true, at: at(50),
    )
    #expect(link?.issue.key == "ACM-412")
    #expect(link?.issue.title == issue412.title)
    #expect(link?.project == issues.webShop)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: added(link), at: at(50))

    #expect(try pieces(issues.context) == [work(0, 20), meeting(20, 30), meeting(30, 40), work(40, nil)])
    #expect(try entryOwners(issues.context) == [
        "work Acme Web shop ACM-412", "meeting Acme Web shop ACM-412",
        "meeting Acme Web shop ACM-412", "work Acme Web shop ACM-412",
    ])
    try expectIntervalsKeepRules(issues.context)
}

@Test func `in Ask each time inside blocks with different issues the form has none, and each piece keeps its own`(
) throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0, minutes: 30, on: issue415)
    try webShopBlock(issues, from: 30)
    let review = meetingEvent(20, 40)

    #expect(try preselected(review, issues, calendarIssue: nil) == "none")

    try issues.engine.take(review, in: issues.desk.acme.id, issue: nil, at: at(50))
    #expect(try entryOwners(issues.context) == [
        "work Acme Web shop ACM-415", "meeting Acme Web shop ACM-415",
        "meeting Acme Web shop ACM-412", "work Acme Web shop ACM-412",
    ])
}

enum NoSharedIssue: CaseIterable, Sendable {
    case otherWorkspace
    case partlyOtherWorkspace
    case blockWithoutIssue
    case blockWithoutProject
}

@Test(arguments: NoSharedIssue.allCases)
func `in Ask each time the form opens with none unless every piece is Acme work on one issue`(
    reason: NoSharedIssue,
) throws {
    let issues = try IssueDesk()
    switch reason {
    case .otherWorkspace:
        try issues.engine.start(issues.desk.globex, minutes: 120, rhythm: .none, at: nine)
    case .partlyOtherWorkspace:
        try webShopBlock(issues, from: 0, minutes: 30)
        try issues.engine.start(issues.desk.globex, minutes: 120, rhythm: .none, at: at(30))
    case .blockWithoutIssue:
        try webShopBlock(issues, from: 0, on: nil)
    case .blockWithoutProject:
        try issues.engine.start(issues.desk.acme, minutes: 120, rhythm: .none, at: nine)
    }

    #expect(try preselected(meetingEvent(20, 40), issues, calendarIssue: nil) == "none")
}

@Test func `a calendar issue the workspace cannot name gives way to the issue its block's work shares`() throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0)
    let gone = MeetingsIssue(projectID: UUID(), key: "ACM-100")

    #expect(try preselected(meetingEvent(20, 40), issues, calendarIssue: gone) == "ACM-412 Web shop")
}

@Test func `with no Issue row the form keeps the calendar's issue alone, never the block's`() throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0)
    let review = meetingEvent(20, 40)

    #expect(try preselected(review, issues, calendarIssue: nil, isShown: false) == "none")
    #expect(try preselected(review, issues, calendarIssue: named("ACM-100", in: issues.webShop), isShown: false)
        == "ACM-100 Web shop")
}

@Test func `the form has no issue for a workspace that is gone, nor with none`() throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0)
    let review = meetingEvent(20, 40)

    for workspaceID in [UUID(), nil] {
        #expect(try issues.engine.preselectedIssue(
            for: review, in: workspaceID, calendarIssue: named("ACM-100", in: issues.webShop), isShown: true,
            at: at(50),
        ) == nil)
    }
}

// MARK: - Another issue

@MainActor
@Test func `another issue gives every meeting piece the pick and its project, and the calendar's issue stays`(
) async throws {
    let issues = try IssueDesk()
    let calendars = try await acmeTeam(.perMonth, for: issues)
    try calendars.setMeetingsIssue(
        named("ACM-120", in: issues.webShop), calendarID: acmeTeam, at: nine, calendar: prague,
    )
    try webShopBlock(issues, from: 30, minutes: 10)
    let review = meetingEvent(20, 50)
    let picked = named("ACM-500", in: issues.mobileApp)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: picked, at: at(60))

    #expect(try pieces(issues.context) == [meeting(20, 30), meeting(30, 40), meeting(40, 50)])
    #expect(try entryOwners(issues.context) == [
        "meeting Acme Mobile app ACM-500", "meeting Acme Mobile app ACM-500", "meeting Acme Mobile app ACM-500",
    ])
    #expect(try inBlock(issues.context) == [false, true, false])
    #expect(calendars.choices.meetingsIssue(ofCalendar: acmeTeam, in: january) == named("ACM-120", in: issues.webShop))
    #expect(calendars.choices.step(logging: review, in: issues.desk.acme.id, calendar: prague)
        == .log(named("ACM-120", in: issues.webShop)))
}

@Test func `another issue inside a block takes the meeting part only, and the work around keeps the block's`(
) throws {
    let issues = try IssueDesk()
    try webShopBlock(issues, from: 0)
    let review = meetingEvent(20, 40)

    try issues.engine.take(review, in: issues.desk.acme.id, issue: named("ACM-436", in: issues.webShop), at: at(50))

    #expect(try entryOwners(issues.context) == [
        "work Acme Web shop ACM-412", "meeting Acme Web shop ACM-436", "work Acme Web shop ACM-412",
    ])
    #expect(try issues.block().issueLink?.issue == issue412)
}

// MARK: - The picker's project, card #204's follow-up

@Test func `the picker starts on the nearest month's project, else on the first project`() throws {
    let issues = try IssueDesk()
    let projects = ProjectRoster.offered(in: issues.desk.acme)
    #expect(projects == [issues.webShop, issues.mobileApp])
    let choices = acmeTeamChoices(
        .perMonth, months: [november: named("ACM-100", in: issues.mobileApp)], in: issues.desk.acme.id,
    )
    var asked: MeetingsMonthPrompt?
    if case let .ask(prompt) = choices.step(logging: decemberReview, in: issues.desk.acme.id, calendar: prague) {
        asked = prompt
    }
    let nearest = try #require(asked?.nearest)

    #expect(ProjectRoster.startingProject(among: projects, named: nearest.issue.projectID) == issues.mobileApp)
    #expect(ProjectRoster.startingProject(among: projects, named: nil) == issues.webShop)
}

@Test func `the picker starts on the stored issue's project, and on the first when it is no longer offered`(
) throws {
    let issues = try IssueDesk()
    let projects = ProjectRoster.offered(in: issues.desk.acme)

    #expect(ProjectRoster.startingProject(among: projects, named: issues.mobileApp.id) == issues.mobileApp)
    #expect(ProjectRoster.startingProject(among: projects, named: issues.reading.id) == issues.webShop)
    #expect(ProjectRoster.startingProject(among: projects, named: UUID()) == issues.webShop)
    #expect(ProjectRoster.startingProject(among: [], named: issues.webShop.id) == nil)
}
