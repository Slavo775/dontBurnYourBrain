@testable import DontBurnCore
import Foundation
import Testing

// Card #204: which issue a meeting of a calendar gets, and when the app asks
// for a month's issue first. The month is the month of the meeting's start,
// read in the calendar passed in, whenever it is logged.

// MARK: - The three modes

@Test func `in Ask each time a meeting logs with no calendar issue, whatever one issue or months are stored`() {
    let choices = acmeTeamChoices(
        .askEachTime, issue: meetingsIssue(), months: [november: meetingsIssue("ACM-120")],
    )

    #expect(choices.meetingsMode(ofCalendar: acmeTeam) == .askEachTime)
    #expect(choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(nil))
    #expect(choices.step(logging: decemberReview, in: acmeWorkspace, calendar: prague) == .log(nil))
    #expect(choices.meetingsIssue(ofCalendar: acmeTeam, in: november) == nil)
}

@Test func `in One issue the meetings of every month log with that issue, and nothing asks`() {
    let issue = meetingsIssue()
    let choices = acmeTeamChoices(.oneIssue, issue: issue, months: [november: meetingsIssue("ACM-120")])
    let january = calendarEvent("Acme weekly", local(1, 4, 9, 30), local(1, 4, 10, 0))

    #expect(choices.meetingsMode(ofCalendar: acmeTeam) == .oneIssue)
    for meeting in [novemberWeekly, decemberReview, january] {
        #expect(choices.step(logging: meeting, in: acmeWorkspace, calendar: prague) == .log(issue))
    }
}

@Test(arguments: [nil, ""])
func `in One issue with none chosen a meeting logs with no calendar issue, as today`(key: String?) {
    let choice = CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace)
    choice.meetingsMode = .oneIssue
    choice.meetingsProjectID = UUID()
    choice.meetingsIssueKey = key
    let choices = CalendarChoices([choice])

    #expect(choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(nil))
}

@Test func `in An issue per month each meeting logs with the issue of its own month`() {
    let (ofNovember, ofDecember) = (meetingsIssue(), meetingsIssue("ACM-120"))
    let choices = acmeTeamChoices(
        .perMonth, issue: meetingsIssue("ACM-1"), months: [november: ofNovember, december: ofDecember],
    )

    #expect(choices.meetingsMode(ofCalendar: acmeTeam) == .perMonth)
    #expect(choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(ofNovember))
    #expect(choices.step(logging: decemberReview, in: acmeWorkspace, calendar: prague) == .log(ofDecember))
    #expect(choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == ofDecember)
}

// MARK: - The new-month prompt

@Test func `in An issue per month no issue carries into a month with none: it asks, naming the month before`() {
    let ofNovember = meetingsIssue()
    let choices = acmeTeamChoices(.perMonth, months: [november: ofNovember])

    let step = choices.step(logging: decemberReview, in: acmeWorkspace, calendar: prague)

    #expect(step == .ask(MeetingsMonthPrompt(
        calendarID: acmeTeam, workspaceID: acmeWorkspace, month: december,
        nearest: MeetingsMonthPrompt.Nearest(month: november, issue: ofNovember),
    )))
    #expect(choices.meetingsIssue(ofCalendar: acmeTeam, in: december) == nil)
}

@Test func `with no month chosen at all, the prompt names no other month`() {
    let choices = acmeTeamChoices(.perMonth, issue: meetingsIssue())

    let step = choices.step(logging: decemberReview, in: acmeWorkspace, calendar: prague)

    #expect(step == .ask(MeetingsMonthPrompt(
        calendarID: acmeTeam, workspaceID: acmeWorkspace, month: december, nearest: nil,
    )))
}

@Test(arguments: [
    // The latest earlier month wins over an earlier one and over any later one.
    ([(2026, 9), (2026, 11), (2027, 1)], (2026, 11)),
    ([(2025, 12), (2027, 3)], (2025, 12)),
    // With no earlier month, the earliest later one.
    ([(2027, 3), (2027, 1)], (2027, 1)),
])
func `the prompt names the nearest month with an issue: the latest earlier one, else the earliest later one`(
    chosen: [(Int, Int)], nearest: (Int, Int),
) {
    let months = Dictionary(uniqueKeysWithValues: chosen.map { year, month in
        (YearMonth(year: year, month: month), meetingsIssue("ACM-\(year % 100)\(month)", in: nil))
    })
    let choices = acmeTeamChoices(.perMonth, months: months)

    let step = choices.step(logging: decemberReview, in: acmeWorkspace, calendar: prague)

    guard case let .ask(prompt) = step else {
        Issue.record("no prompt: \(step)")
        return
    }
    let expected = YearMonth(year: nearest.0, month: nearest.1)
    #expect(prompt.month == december)
    #expect(prompt.nearest?.month == expected)
    #expect(prompt.nearest?.issue == months[expected])
}

// MARK: - The month of a meeting

@Test func `a November meeting logged in December goes to November's issue, and one with no issue asks for November`() {
    let (ofNovember, ofDecember) = (meetingsIssue(), meetingsIssue("ACM-120"))
    let both = acmeTeamChoices(.perMonth, months: [november: ofNovember, december: ofDecember])
    let decemberOnly = acmeTeamChoices(.perMonth, months: [december: ofDecember])

    #expect(both.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(ofNovember))
    #expect(decemberOnly.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .ask(
        MeetingsMonthPrompt(
            calendarID: acmeTeam, workspaceID: acmeWorkspace, month: november,
            nearest: MeetingsMonthPrompt.Nearest(month: december, issue: ofDecember),
        ),
    ))
}

@Test func `a meeting across midnight into a new month counts in the month of its start`() {
    let (ofNovember, ofDecember) = (meetingsIssue(), meetingsIssue("ACM-120"))
    let choices = acmeTeamChoices(.perMonth, months: [november: ofNovember, december: ofDecember])
    let lateCall = calendarEvent("Late call", local(11, 30, 23, 30), local(12, 1, 0, 30))

    #expect(choices.step(logging: lateCall, in: acmeWorkspace, calendar: prague) == .log(ofNovember))
}

@Test func `the month is read in the calendar passed in, so its time zone decides`() {
    // 23:30 on 30 November in London is 0:30 on 1 December in Prague.
    var london = Calendar(identifier: .gregorian)
    london.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
    let start = local(12, 1, 0, 30)
    let lateCall = calendarEvent("Late call", start, start.addingTimeInterval(1800))
    let (ofNovember, ofDecember) = (meetingsIssue(), meetingsIssue("ACM-120"))
    let choices = acmeTeamChoices(.perMonth, months: [november: ofNovember, december: ofDecember])

    #expect(YearMonth(start, in: london) == november)
    #expect(choices.step(logging: lateCall, in: acmeWorkspace, calendar: prague) == .log(ofDecember))
    #expect(choices.step(logging: lateCall, in: acmeWorkspace, calendar: london) == .log(ofNovember))
}

// MARK: - A calendar's issue stays in its workspace

@Test(arguments: [MeetingsIssueMode.oneIssue, .perMonth])
func `a meeting logged in another workspace, or in none, never gets its calendar's issue and is never asked about`(
    mode: MeetingsIssueMode,
) {
    let choices = acmeTeamChoices(mode, issue: meetingsIssue(), months: [november: meetingsIssue()])

    for workspace in [globexWorkspace, nil] {
        #expect(choices.step(logging: novemberWeekly, in: workspace, calendar: prague) == .log(nil))
        #expect(choices.step(logging: decemberReview, in: workspace, calendar: prague) == .log(nil))
    }
}

@Test(arguments: [MeetingsIssueMode.oneIssue, .perMonth])
func `a calendar that does not count, or has no workspace, logs as today, whatever is stored`(
    mode: MeetingsIssueMode,
) {
    let issue = meetingsIssue()
    let notCounted = acmeTeamChoices(mode, issue: issue, months: [november: issue], isCounted: false)
    let noWorkspace = acmeTeamChoices(mode, issue: issue, months: [november: issue], in: nil)

    for choices in [notCounted, noWorkspace] {
        #expect(choices.meetingsMode(ofCalendar: acmeTeam) == .askEachTime)
        #expect(choices.meetingsIssue(ofCalendar: acmeTeam, in: november) == nil)
        #expect(choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(nil))
        #expect(choices.step(logging: decemberReview, in: nil, calendar: prague) == .log(nil))
    }
}

@Test func `with no calendar choices at all, every meeting logs as today`() {
    let choices = CalendarChoices([])

    #expect(choices.meetingsMode(ofCalendar: acmeTeam) == .askEachTime)
    #expect(choices.step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(nil))
}

@Test func `an unknown stored mode reads as Ask each time`() {
    let choice = CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace)
    choice.meetingsModeRaw = "everyOtherWeek"
    choice.meetingsIssueKey = "ACM-100"

    #expect(choice.meetingsMode == .askEachTime)
    #expect(CalendarChoices([choice]).step(logging: novemberWeekly, in: acmeWorkspace, calendar: prague) == .log(nil))
}
