@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #204: each calendar names the issue its meetings are logged to. The
// meetings issue is ACM-100 in Acme's Web shop, and a month's another one,
// such as ACM-120. Months are read in Prague. Every title is invented.

/// November 2026.
let november = YearMonth(year: 2026, month: 11)

/// December 2026.
let december = YearMonth(year: 2026, month: 12)

/// The meetings issue `key`, ACM-100 unless said otherwise, of the project `projectID`.
func meetingsIssue(_ key: String = "ACM-100", in projectID: UUID? = UUID()) -> MeetingsIssue {
    MeetingsIssue(projectID: projectID, key: key)
}

/// Acme team counted, unless said otherwise, in `workspace`, Acme's unless
/// said otherwise, with `mode`, its one issue `issue`, and the issue of each
/// month of `months`, as the local store keeps them.
func acmeTeamChoices(
    _ mode: MeetingsIssueMode, issue: MeetingsIssue? = nil, months: [YearMonth: MeetingsIssue] = [:],
    in workspace: UUID? = acmeWorkspace, isCounted: Bool = true,
) -> CalendarChoices {
    let choice = CalendarChoice(calendarID: acmeTeam, isCounted: isCounted, workspaceID: workspace)
    choice.meetingsMode = mode
    choice.meetingsProjectID = issue?.projectID
    choice.meetingsIssueKey = issue?.key
    let rows = months.map { MeetingsMonth(calendarID: acmeTeam, month: $0.key, issue: $0.value) }
    return CalendarChoices([choice], months: rows)
}

/// Acme weekly on Monday 30 November 2026, from 9:30 to 10:00.
let novemberWeekly = calendarEvent("Acme weekly", local(11, 30, 9, 30), local(11, 30, 10, 0))

/// Acme design review on Tuesday 1 December 2026, from 10:30 to 11:30.
let decemberReview = calendarEvent("Acme design review", local(12, 1, 10, 30), local(12, 1, 11, 30))

/// Each entry, earliest first, as `kind workspace project key`, with `-` for none.
func entryOwners(_ context: ModelContext) throws -> [String] {
    try entries(context).map { entry in
        let project = entry.project?.name ?? "-"
        return "\(entry.kind) \(entry.workspace?.name ?? "-") \(project) \(entry.issueLink?.key ?? "-")"
    }
}
