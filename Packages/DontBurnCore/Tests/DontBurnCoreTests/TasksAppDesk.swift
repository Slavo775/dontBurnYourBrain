@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

/// Midnight at the start of nine's day in Prague.
let nineDay = prague.startOfDay(for: nine)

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
        accepted.trackerAccountID = UUID(uuidString: key) == nil ? project.trackerAccount?.acceptedID : nil
        context.insert(accepted)
        try context.save()
        return accepted
    }

    /// The review of the day of `day` read at `now`, with the time that both
    /// trackers keep, and what goes by itself from `since` on.
    func review(day: Date = nine, now: Date = at(600), since: Date? = nil) throws -> TimeReview {
        try TimeReview(day: day, in: context, now: now, calendar: prague, writesSince: since) {
            $0.kind.capabilities.contains(.keepTime)
        }
    }

    /// The row of `key` in the review of `day`.
    func row(_ key: String?, day: Date = nine, since: Date? = nil) throws -> TimeReview.Row {
        try #require(try review(day: day, since: since).rows.first { $0.issue?.key == key })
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

    /// Writes by itself at `now` what is due since `since`, as a few seconds
    /// after a change that touched the days `changed`.
    @MainActor
    func write(since: Date = nineDay, changed: Set<Date> = [], at now: Date = at(600)) async throws {
        let days = TimeReview.daysToWrite(since: .distantPast, changed: changed, now: now, calendar: prague)
        try await sender().write(days, since: since, calendar: prague) { now }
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

/// The stand-in, whose answer to one call of an operation is lost.
final class LosingTasksApp: TasksAppCalling {
    private let app: StandInTasksApp
    private let operation: String
    private let left: Mutex<Int>

    /// Loses the answer to the call number `call` of `operation`, once it took effect.
    init(_ app: StandInTasksApp, call: Int, of operation: String) {
        self.app = app
        self.operation = operation
        left = Mutex(call)
    }

    func answer(to call: Data) async throws -> Data {
        let answer = try await app.answer(to: call)
        guard try JSONDecoder().decode(StandInCall.self, from: call).operation == operation else { return answer }
        let isLost = left.withLock { left in
            left -= 1
            return left == 0
        }
        guard !isLost else { throw IssueTrackerError.noAnswer }
        return answer
    }
}
