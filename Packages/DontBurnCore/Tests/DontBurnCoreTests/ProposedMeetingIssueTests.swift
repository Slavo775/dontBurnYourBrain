@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #206: each meeting in Proposed's group shows the issue Accept's form
// opens with, card #204's calendar issue first, taken from the choices as
// they stand, so a change in Settings or in the new-month prompt shows at
// once. Times are minutes after nine on Thursday 15 January 2026, read in
// Prague at 10:50 on that day's clock. Every title is invented.

/// 9:50 UTC, 10:50 in Prague, after each meeting here ended.
private let afterMeetings = at(50)

private let january = YearMonth(nine, in: prague)

/// The issue `key` of `project`, as a calendar names it.
private func named(_ key: String, in project: Project) -> MeetingsIssue {
    MeetingsIssue(projectID: project.id, key: key)
}

/// Each meeting of the group as `title: key project`, or `title: none`, read
/// from `days` with `choices`, which may differ from the days' own.
private func issueLines(
    _ issues: IssueDesk, _ days: [MeetingDay], choices: CalendarChoices? = nil,
    keepsTime: (TrackerAccount) -> Bool = sampleKeepsTime,
) throws -> [String] {
    try ProposedMeetings(
        days, choices: choices ?? days.first?.choices ?? CalendarChoices([]), log: AgentTimeLog(),
        in: issues.context, now: afterMeetings, calendar: prague, keepsTime: keepsTime,
    ).meetings.map { meeting in
        let issue = meeting.issue.map { "\($0.issue.key) \($0.project.name)" } ?? "none"
        return "\(meeting.offer.meeting.title): \(issue)"
    }
}

/// Acme team counted in Acme, in `mode`, as Settings keeps it.
@MainActor
private func acmeTeamConnection(_ mode: MeetingsIssueMode, for issues: IssueDesk) async throws -> CalendarConnection {
    let calendars = try allowedConnection(localCalendarContext())
    try await calendars.reload()
    try calendars.setCounted(true, calendarID: acmeTeam)
    try calendars.setWorkspace(issues.desk.acme.id, calendarID: acmeTeam)
    try calendars.setMeetingsMode(mode, calendarID: acmeTeam)
    return calendars
}

@Test func `in One issue each Acme row shows the calendar's issue, and a calendar in no workspace gives none`(
) throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40, title: "Design review")
    let oneIssue = acmeTeamChoices(.oneIssue, issue: named("ACM-100", in: issues.webShop), in: issues.desk.acme.id)

    #expect(try issueLines(issues, [dayOfNine([review], choices: oneIssue)]) == ["Design review: ACM-100 Web shop"])

    let noWorkspace = acmeTeamChoices(.oneIssue, issue: named("ACM-100", in: issues.webShop), in: nil)
    let proposed = try ProposedMeetings(
        [dayOfNine([review], choices: noWorkspace)], choices: noWorkspace, log: AgentTimeLog(), in: issues.context,
        now: afterMeetings, calendar: prague, keepsTime: sampleKeepsTime,
    )
    let meeting = try #require(proposed.meetings.first)
    #expect(meeting.issue == nil)
    #expect(meeting.offer.workspace == nil)
}

@Test func `in An issue per month a row shows the month's issue, and none while the month still needs one`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40, title: "Design review")
    let set = acmeTeamChoices(
        .perMonth, months: [january: named("ACM-120", in: issues.mobileApp)], in: issues.desk.acme.id,
    )
    let unset = acmeTeamChoices(
        .perMonth, months: [december: named("ACM-120", in: issues.mobileApp)], in: issues.desk.acme.id,
    )

    #expect(try issueLines(issues, [dayOfNine([review], choices: set)]) == ["Design review: ACM-120 Mobile app"])
    #expect(try issueLines(issues, [dayOfNine([review], choices: unset)]) == ["Design review: none"])
}

@Test func `in Ask each time a row shows the issue of the block its time lies in, while a tracker keeps time`() throws {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 30, project: issues.webShop, issue: issue412, rhythm: .none, at: nine,
    )
    let review = meetingEvent(5, 25, title: "Design review")
    let ask = acmeTeamChoices(.askEachTime, in: issues.desk.acme.id)
    let oneIssue = acmeTeamChoices(.oneIssue, issue: named("ACM-100", in: issues.webShop), in: issues.desk.acme.id)

    #expect(try issueLines(issues, [dayOfNine([review], choices: ask)]) == ["Design review: ACM-412 Web shop"])

    // With no tracker that keeps time there is no Issue row, so only the calendar's issue shows.
    #expect(try issueLines(issues, [dayOfNine([review], choices: ask)]) { _ in false } == ["Design review: none"])
    #expect(try issueLines(issues, [dayOfNine([review], choices: oneIssue)]) { _ in false } == [
        "Design review: ACM-100 Web shop",
    ])
}

@Test func `the rows follow the choices as they stand, not the choices the days were read with`() throws {
    let issues = try IssueDesk()
    let days = [dayOfNine(
        [meetingEvent(0, 20, title: "Standup"), meetingEvent(20, 40, title: "Design review")],
        choices: acmeTeamChoices(.askEachTime, in: issues.desk.acme.id),
    )]
    #expect(try issueLines(issues, days) == ["Standup: none", "Design review: none"])

    let oneIssue = acmeTeamChoices(.oneIssue, issue: named("ACM-100", in: issues.webShop), in: issues.desk.acme.id)
    #expect(try issueLines(issues, days, choices: oneIssue) == [
        "Standup: ACM-100 Web shop", "Design review: ACM-100 Web shop",
    ])

    let back = acmeTeamChoices(.askEachTime, in: issues.desk.acme.id)
    #expect(try issueLines(issues, days, choices: back) == ["Standup: none", "Design review: none"])
}

@MainActor
@Test func `a pick on the new-month prompt gives the month's other meetings in the group that issue`() async throws {
    let issues = try IssueDesk()
    let calendars = try await acmeTeamConnection(.perMonth, for: issues)
    let standup = meetingEvent(0, 20, title: "Standup")
    let review = meetingEvent(20, 40, title: "Design review")
    let days = [dayOfNine([standup, review], choices: calendars.choices)]
    #expect(try issueLines(issues, days, choices: calendars.choices) == ["Standup: none", "Design review: none"])

    var opened: [MeetingsIssue?] = []
    let prompt = try #require(calendars.log(standup, in: issues.desk.acme.id, calendar: prague) { opened.append($0) })
    try calendars.pick(named("ACM-120", in: issues.webShop), on: prompt) { opened.append($0) }

    #expect(opened == [named("ACM-120", in: issues.webShop)])
    #expect(try issueLines(issues, days, choices: calendars.choices) == [
        "Standup: ACM-120 Web shop", "Design review: ACM-120 Web shop",
    ])
}

@Test func `a row's issue is the one Accept's form opens with, and Add gives the meeting that issue`() throws {
    let issues = try IssueDesk()
    let review = meetingEvent(20, 40, title: "Design review")
    let oneIssue = acmeTeamChoices(.oneIssue, issue: named("ACM-412", in: issues.webShop), in: issues.desk.acme.id)
    let days = [dayOfNine([review], choices: oneIssue)]
    let proposed = try ProposedMeetings(
        days, choices: oneIssue, log: AgentTimeLog(), in: issues.context, now: afterMeetings, calendar: prague,
        keepsTime: sampleKeepsTime,
    )
    let meeting = try #require(proposed.meetings.first)
    let link = try #require(meeting.issue)

    try issues.engine.take(
        meeting.offer.meeting, in: meeting.offer.workspace?.id,
        issue: MeetingsIssue(projectID: link.project.id, picked: link.issue), note: "Design review",
        at: afterMeetings,
    )

    #expect(try entryOwners(issues.context) == ["meeting Acme Web shop ACM-412"])
    #expect(try issueLines(issues, days, choices: oneIssue).isEmpty)
}

// MARK: - The window and its redraw

@Test func `the window runs from midnight 13 days before to the next midnight, whatever the time of day`() {
    for now in [local(12, 7), local(12, 7, 12), local(12, 7, 23, 59, second: 59)] {
        let window = ProposedMeetings.window(at: now, calendar: prague)
        #expect(window.start == local(11, 24))
        #expect(window.end == local(12, 8))
    }
}

@Test func `the window across a change of the clocks still holds 14 calendar days`() {
    let autumn = ProposedMeetings.window(at: local(11, 2, 12), calendar: prague)
    #expect(autumn.start == local(10, 20))
    #expect(autumn.end == local(11, 3))
    #expect(autumn.duration == TimeInterval(14 * 24 + 1) * 3600)

    let spring = ProposedMeetings.window(at: local(4, 5, 12), calendar: prague)
    #expect(spring.start == local(3, 23))
    #expect(spring.end == local(4, 6))
    #expect(spring.duration == TimeInterval(14 * 24 - 1) * 3600)
}

@Test func `the group is drawn again when the next meeting ends, and never for one that ended`() {
    let day = MeetingDay(local(12, 7), in: prague, events: [
        calendarEvent("Weekly", monday(9), monday(10)), calendarEvent("Review", monday(10, 30), monday(11, 30)),
        calendarEvent("Planning", monday(14), monday(15), in: globexProjects),
    ], choices: bothCounted)
    let empty = MeetingDay(local(12, 8), in: prague, events: [], choices: bothCounted)

    #expect(ProposedMeetings.nextRedraw(of: [empty, day], after: monday(9, 30)) == monday(10))
    #expect(ProposedMeetings.nextRedraw(of: [day], after: monday(10)) == monday(11, 30))
    #expect(ProposedMeetings.nextRedraw(of: [day], after: monday(15)) == nil)
    #expect(ProposedMeetings.nextRedraw(of: [empty], after: monday(9)) == nil)
    #expect(ProposedMeetings.nextRedraw(of: [], after: monday(9)) == nil)
}
