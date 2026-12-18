@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212's helpers: AI time accepted onto a task, Report mode read on
// ``friday`` (Friday 20 November 2026) in Prague, and its numbers in minutes.

extension TaskDesk {
    var acme: Workspace {
        issues.desk.acme
    }

    var globex: Workspace {
        issues.desk.globex
    }

    /// `minutes` of AI time accepted onto `task` for the day of `day`, from
    /// `start`, as ``ProposedTime/Proposal/accept(onto:in:)`` stores it.
    @discardableResult
    func accept(_ minutes: Int, on task: OwnTask, day: Date, from start: Date) throws -> AcceptedProposal {
        let project = try #require(task.project)
        let accepted = AcceptedProposal(
            day: prague.startOfDay(for: day), projectID: project.id, issueKey: task.id.uuidString,
        )
        accepted.minutes = minutes
        accepted.start = start
        context.insert(accepted)
        try context.save()
        return accepted
    }

    /// Report mode for `period` at `now` with `calendar`.
    func report(
        _ period: ReportPeriod, filter: OwnTaskList.Filter = .all, workspace: UUID? = nil, project: UUID? = nil,
        now: Date = friday, calendar: Calendar = prague,
    ) throws -> OwnTaskReport {
        try OwnTaskReport(
            in: context, period: period, filter: filter, workspace: workspace, project: project, now: now,
            calendar: calendar,
        )
    }
}

/// The week of `date`, from `calendar`'s first weekday.
func reportWeek(of date: Date = friday, calendar: Calendar = prague) -> ReportPeriod {
    ReportPeriod(HistoryRange(.week, containing: date, calendar: calendar))
}

/// The month of `date`.
func reportMonth(of date: Date = friday, calendar: Calendar = prague) -> ReportPeriod {
    ReportPeriod(HistoryRange(.month, containing: date, calendar: calendar))
}

/// Tracked, AI and Total of `time` in whole minutes, for comparing with numbers counted by hand.
func minutes(_ time: TaskTally) -> [Int] {
    [time.tracked, time.fromAI, time.total].map { Int($0 / 60) }
}

/// The report's lines as `name tracked/AI/total` in minutes, in its order:
/// each project as `Workspace · Project`, then its tasks indented.
func lines(_ report: OwnTaskReport) -> [String] {
    report.groups.flatMap { group in
        ["\(group.project.workspace?.name ?? "") · \(group.project.name) \(numbers(group.time))"]
            + group.rows.map { "  \($0.task.title) \(numbers($0.time))" }
    }
}

private func numbers(_ time: TaskTally) -> String {
    minutes(time).map(String.init).joined(separator: "/")
}

/// The tasks of the November desk.
struct November {
    let desk: TaskDesk
    let retry: OwnTask
    let staging: OwnTask
    let footer: OwnTask

    /// Data platform's "Retry the nightly import" (GLX-101) with time by the
    /// timer, by hand, from a calendar and from AI, and its done "Set up the
    /// staging database" (GLX-97); Web shop's "Fix the footer", no reference.
    ///
    /// | Task | Day | Time | Source | Minutes |
    /// |---|---|---|---|---|
    /// | retry | Fri 30 Oct | 10:00–11:00 | timer | 60 |
    /// | retry | Mon 2 Nov | 09:00–09:45 | by hand | 45 |
    /// | footer | Fri 13 Nov | 09:00–11:00 | timer | 120 |
    /// | footer | Mon 16 Nov | 10:00–11:00 | timer | 60 |
    /// | retry | Tue 17 Nov | 09:00–10:30 | timer | 90 |
    /// | retry | Tue 17 Nov | from 11:00 | AI | 45 |
    /// | retry | Wed 18 Nov | 13:00–14:15 | by hand | 75 |
    /// | retry | Thu 19 Nov | 10:00–10:30 | calendar | 30 |
    /// | staging | Thu 19 Nov | 15:00–15:20 | timer | 20 |
    init() throws {
        desk = try TaskDesk()
        retry = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
        staging = try desk.task("Set up the staging database", reference: "GLX-97", in: desk.dataPlatform)
        footer = try desk.task("Fix the footer", in: desk.webShop)
        try desk.roster.mark(staging, as: .done)
        try desk.entry(on: retry, local(10, 30, 10), local(10, 30, 11))
        try desk.entry(on: retry, local(11, 2, 9), local(11, 2, 9, 45), source: .manual)
        try desk.entry(on: footer, local(11, 13, 9), local(11, 13, 11))
        try desk.entry(on: footer, local(11, 16, 10), local(11, 16, 11))
        try desk.entry(on: retry, local(11, 17, 9), local(11, 17, 10, 30))
        try desk.accept(45, on: retry, day: local(11, 17), from: local(11, 17, 11))
        try desk.entry(on: retry, local(11, 18, 13), local(11, 18, 14, 15), source: .manual)
        try desk.entry(on: retry, local(11, 19, 10), local(11, 19, 10, 30), source: .calendar)
        try desk.entry(on: staging, local(11, 19, 15), local(11, 19, 15, 20))
    }
}
