@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// The review desk with Globex's Data platform on the Tasks app, in its
/// project Globex API, beside Acme's Web shop on Jira. The Tasks app is the
/// stand-in in memory.
struct TasksAppDesk {
    let desk: ReviewDesk
    let app = StandInTasksApp()
    let account = TrackerAccount(kind: .tasksApp, baseAddress: acmeTasksAddress, displayName: "Tasks app")

    /// The task of Globex API.
    static let nightlyImport = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-5", title: "Nightly import fails")
    /// A task of another project there.
    static let footer = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-1", title: "Fix the footer")

    init() throws {
        desk = try ReviewDesk()
        desk.context.insert(account)
        desk.dataPlatform.useTracker(account)
        desk.dataPlatform.trackerScope = "globex-api"
        try desk.context.save()
    }

    var context: ModelContext {
        desk.context
    }

    var project: Project {
        desk.dataPlatform
    }

    /// A finished entry on Data platform from `start` to `end` minutes after nine, naming `issue`, with `note`.
    @discardableResult
    func entry(
        _ start: Double, _ end: Double, on issue: DontBurnCore.Issue? = nightlyImport, note: String = "",
    ) throws -> TimeEntry {
        let entry = try insert(context, desk.issues.desk.globex, at(start), at(end), project: project)
        try entry.link(fitting: issue)
        entry.note = note
        try context.save()
        return entry
    }

    /// A new project of Globex on the same place of the Tasks app, listed before `project`.
    func project(before project: Project) throws -> Project {
        let other = Project(name: "Data export", workspace: desk.issues.desk.globex)
        context.insert(other)
        other.useTracker(account)
        other.trackerScope = "globex-api"
        other.sortOrder = project.sortOrder - 1
        try context.save()
        return other
    }

    /// Agent time of `minutes` he accepted onto `key` on nine's day, begun `start` minutes after nine.
    @discardableResult
    func accept(_ minutes: Int, on key: String = "T-5", from start: Double = 0) throws -> AcceptedProposal {
        let accepted = AcceptedProposal(day: prague.startOfDay(for: nine), projectID: project.id, issueKey: key)
        accepted.minutes = minutes
        accepted.start = at(start)
        accepted.trackerAccountID = project.trackerAccount?.acceptedID
        context.insert(accepted)
        try context.save()
        return accepted
    }

    /// The review of the day of `day` read at `now`, with the time that both trackers keep.
    func review(day: Date = nine, now: Date = at(600)) throws -> TimeReview {
        try TimeReview(day: day, in: context, now: now, calendar: prague) {
            $0.kind.capabilities.contains(.keepTime)
        }
    }

    /// The row of `key` in the review of `day`.
    func row(_ key: String?, day: Date = nine) throws -> TimeReview.Row {
        try #require(try review(day: day).rows.first { $0.issue?.key == key })
    }

    /// A sender that reaches the stand-in for the Tasks app's account and `jira` for every other.
    @MainActor
    func sender(jira: WorklogTracker = WorklogTracker()) -> WorklogSender {
        WorklogSender(context: context, timeZone: prague.timeZone) { [app] account in
            guard account.kind == .tasksApp else { return jira }
            return try TasksAppTracker(address: account.baseAddress, project: nil, program: app)
        }
    }

    /// A sender that reaches `program` alone.
    @MainActor
    func sender(through program: any TasksAppCalling) -> WorklogSender {
        WorklogSender(context: context, timeZone: prague.timeZone) { account in
            try TasksAppTracker(address: account.baseAddress, project: nil, program: program)
        }
    }

    /// Prepares the review of `day` and sends every step, as pressing Send on the sheet does.
    @MainActor
    @discardableResult
    func sendDay(_ day: Date = nine) async throws -> [WorklogStep] {
        let steps = try await sender().prepare(review(day: day))
        try await sender().send(steps) { sentTime }
        return steps
    }
}
