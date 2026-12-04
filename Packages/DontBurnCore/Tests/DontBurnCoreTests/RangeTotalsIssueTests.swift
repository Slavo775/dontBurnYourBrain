@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #109 in History: the time per issue under its project, or under the
// workspace for entries without a project, in the day, the week and the month.

/// The counted time per `workspace/project/key` of the day views, added up by
/// hand, with `-` for no project. An item that does not count adds nothing.
private func byIssue(_ logs: [DayLog]) -> [String: TimeInterval] {
    logs.flatMap(\.items).reduce(into: [:]) { sums, item in
        guard let key = item.entry.issueLink?.key else { return }
        let name = "\(item.entry.workspace?.name ?? "")/\(item.entry.project?.name ?? "-")/\(key)"
        sums[name, default: 0] += item.counts ? item.length : 0
    }
}

/// The time per `workspace/project/key` of `totals`, with `-` for no project.
private func byIssue(_ totals: [RangeTotals.WorkspaceTotal]) -> [String: TimeInterval] {
    var sums: [String: TimeInterval] = [:]
    for total in totals {
        for issue in total.issues {
            sums["\(total.workspace.name)/-/\(issue.key)"] = issue.time.tracked
        }
        for project in total.projects {
            for issue in project.issues {
                sums["\(total.workspace.name)/\(project.project.name)/\(issue.key)"] = issue.time.tracked
            }
        }
    }
    return sums
}

/// The day logs of `range`, as History reads them on `now`.
private func logs(of range: HistoryRange, in context: ModelContext, now: Date) throws -> [DayLog] {
    try range.days(calendar: prague).map { try DayLog(day: $0, in: context, now: now, calendar: prague) }
}

@Test func `with the sample history each issue's time is the sum of its entries in the day, week and month`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: friday)
    try SampleData.seedHistory(into: context, now: friday, calendar: prague)
    let yesterday = try DayLog(day: local(11, 19), in: context, now: friday, calendar: prague)

    let day = RangeTotals.tally([yesterday]).totals
    #expect(byIssue(day) == byIssue([yesterday]))
    #expect(byIssue(day).keys.contains("Acme/Mobile app/ACM-413"))
    for span in HistoryRange.Span.allCases {
        let range = HistoryRange(span, containing: friday, calendar: prague)
        let totals = try RangeTotals(range, in: context, now: friday, calendar: prague)
        let days = try logs(of: range, in: context, now: friday)

        #expect(byIssue(totals.totals) == byIssue(days))
        #expect(Set(byIssue(totals.totals).keys).isSuperset(of: [
            "Acme/Web shop/ACM-412", "Acme/Web shop/ACM-415", "Acme/Mobile app/ACM-413",
            "Globex/Data platform/GLX-88",
        ]))
        for bar in totals.bars {
            #expect(byIssue(bar.totals) == byIssue(bar.days))
        }
    }
}

/// An entry of `workspace` from `start` to `end` minutes after nine, in `project`, naming `issue` as it takes it.
@discardableResult
private func addEntry(
    _ desk: IssueDesk, _ workspace: Workspace, _ start: Double, _ end: Double, kind: TimeEntryKind = .work,
    project: Project? = nil, issue: DontBurnCore.Issue?,
) throws -> TimeEntry {
    let entry = try insert(desk.context, workspace, at(start), at(end), kind: kind, project: project)
    try entry.link(fitting: issue)
    try desk.context.save()
    return entry
}

/// The totals of the day of nine, read two hours after it.
private func dayTotals(_ desk: IssueDesk) throws -> [RangeTotals.WorkspaceTotal] {
    try RangeTotals.tally([DayLog(day: nine, in: desk.context, now: at(120), calendar: prague)]).totals
}

@Test func `the issues of entries without a project are counted under their workspace`() throws {
    let desk = try IssueDesk()
    try addEntry(desk, desk.desk.acme, 0, 30, issue: typed413)
    try addEntry(desk, desk.desk.acme, 30, 45, project: desk.webShop, issue: issue412)

    let acme = try #require(try dayTotals(desk).first)

    #expect(acme.issues.map(\.key) == ["ACM-413"])
    #expect(acme.issues.first?.time.tracked == TimeInterval(30 * 60))
    #expect(acme.projects.first?.issues.map(\.key) == ["ACM-412"])
    #expect(acme.projects.first?.issues.first?.time.tracked == TimeInterval(15 * 60))
}

@Test func `a break that does not count leaves its issue's time alone, and one that counts adds to breaks`() throws {
    let desk = try IssueDesk()
    desk.desk.personal.breaksCount = false
    try addEntry(desk, desk.desk.personal, 0, 30, issue: typed413)
    try addEntry(desk, desk.desk.personal, 30, 40, kind: .break, issue: typed413)
    try addEntry(desk, desk.desk.acme, 40, 60, issue: typed413)
    try addEntry(desk, desk.desk.acme, 60, 70, kind: .break, issue: typed413)

    let totals = try dayTotals(desk)

    let acme = try #require(totals.first { $0.workspace === desk.desk.acme }?.issues.first)
    let personal = try #require(totals.first { $0.workspace === desk.desk.personal }?.issues.first)
    #expect(personal.time == Tally(tracked: 30 * 60, breaks: 0))
    #expect(acme.time == Tally(tracked: 30 * 60, breaks: 10 * 60))
}

@Test func `an issue's row takes its latest title that is not empty, and rows go by key in Finder's order`() throws {
    let desk = try IssueDesk()
    func typed(_ key: String, _ title: String) -> DontBurnCore.Issue {
        DontBurnCore.Issue(trackerKind: nil, key: key, title: title)
    }
    try addEntry(desk, desk.desk.acme, 0, 10, issue: typed("ACM-10", "Old title"))
    try addEntry(desk, desk.desk.acme, 10, 20, issue: typed("ACM-10", "New title"))
    try addEntry(desk, desk.desk.acme, 20, 30, issue: typed("ACM-10", ""))
    try addEntry(desk, desk.desk.acme, 30, 40, issue: typed("ACM-9", ""))

    let acme = try #require(try dayTotals(desk).first)

    #expect(acme.issues.map(\.key) == ["ACM-9", "ACM-10"])
    #expect(acme.issues.map(\.title) == ["", "New title"])
    #expect(acme.issues.map(\.time.tracked) == [10 * 60, 30 * 60])
}
