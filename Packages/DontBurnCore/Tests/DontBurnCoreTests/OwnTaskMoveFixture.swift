@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

/// Globex's Data platform with own tasks alone, and time on three of them,
/// before they move into the Tasks app, which is the stand-in in memory.
///
/// "Retry the nightly import" has 45 and 15 minutes of nine's day, 30 more of
/// agents and 30 of the day before, and "Write up the warehouse schema" 90 of
/// that day. "Set up the staging database" is done, with 120 minutes three
/// days before. "Tidy the import dashboards" is only planned for tomorrow.
@MainActor
struct MoveDesk {
    let desk: TasksAppDesk
    let retry: OwnTask
    let schema: OwnTask
    let dashboards: OwnTask
    let staging: OwnTask

    init() throws {
        desk = try TasksAppDesk()
        desk.project.useTracker(nil)
        desk.project.usesOwnTasks = true
        let roster = OwnTaskRoster(context: desk.context)
        retry = try roster.create(
            title: "Retry the nightly import", reference: "GLX-101", note: "Three tries.\nThen it gives up.",
            in: desk.project,
        )
        schema = try roster.create(
            title: "Write up the warehouse schema", reference: "https://example.com/tickets/42", in: desk.project,
        )
        dashboards = try roster.create(title: "Tidy the import dashboards", in: desk.project)
        staging = try roster.create(
            title: "Set up the staging database", reference: "see the wiki", note: "Two sizes up.", in: desk.project,
        )
        try roster.mark(staging, as: .done)
        try desk.entry(0, 45, on: retry.issue, note: "Read the log")
        try desk.entry(60, 75, on: retry.issue)
        try desk.entry(-1440, -1410, on: retry.issue)
        try desk.entry(-1320, -1230, on: schema.issue, note: "Tables first")
        try desk.entry(-4320, -4200, on: staging.issue)
        try desk.accept(30, on: retry.id.uuidString)
        let block = TimeBlock(workspace: globex, plannedStart: at(1500), plannedMinutes: 30, state: .planned)
        desk.context.insert(block)
        block.project = desk.project
        try block.link(fitting: dashboards.issue)
        try desk.context.save()
    }

    var app: StandInTasksApp {
        desk.app
    }

    var project: Project {
        desk.project
    }

    var globex: Workspace {
        desk.desk.issues.desk.globex
    }

    /// Puts there what the owner brought in with a file of all hours but the
    /// schema's: two tasks, done as such a file has them, one by its ticket and one by its title.
    func bringFileOfHours() {
        app.change { state in
            state.projects.append(StandInProject(slug: "Data-platform", name: "Data-platform"))
            state.tasks.append(StandInTask(
                id: "T-6", title: "Nightly retries", project: "Data-platform", status: "done", links: ["GLX-101"],
                time: [
                    StandInEntry(id: "h1", day: "2026-01-14", start: "10:00", minutes: 30),
                    StandInEntry(id: "h2", day: "2026-01-15", start: "10:00", minutes: 45),
                    StandInEntry(id: "h3", day: "2026-01-15", start: "11:00", minutes: 15),
                    StandInEntry(id: "h4", day: "2026-01-15", start: "", minutes: 30, kind: "agent"),
                ],
            ))
            state.tasks.append(StandInTask(
                id: "T-7", title: "Set up the staging database", project: "Data-platform", status: "done",
                time: [StandInEntry(id: "h1", day: "2026-01-12", start: "10:00", minutes: 120)],
            ))
        }
    }

    /// A move of Data platform, with a sender of its own as after a launch, both through `program`.
    func move(through program: (any TasksAppCalling)? = nil, since: Date? = nil) -> OwnTaskMove {
        let tracker = { [desk] in
            try TasksAppTracker(address: acmeTasksAddress, project: nil, program: program ?? desk.app)
        }
        let sender = WorklogSender(context: desk.context, timeZone: prague.timeZone) { _ in try tracker() }
        return OwnTaskMove(
            of: project, into: desk.account, sender: sender, calendar: prague, writesSince: since, tracker: tracker,
        )
    }

    /// Counts and moves everything at `now`, and gives how it ended.
    @discardableResult
    func moveAll(at now: Date = at(600)) async -> OwnTaskMove {
        let move = move()
        await move.count(at: now)
        await move.move { now }
        return move
    }

    /// The entries here with everything but their issue, by their start.
    func entries() -> [String] {
        (project.entries ?? []).sorted { $0.start < $1.start }.map { entry in
            let end = entry.end.map { "\(nine.distance(to: $0) / 60)" } ?? "-"
            return "\(nine.distance(to: entry.start) / 60)-\(end) \(entry.kindRaw) \(entry.sourceRaw) \(entry.note)"
        }
    }

    /// The tasks of Data platform there, by title, with their time by day.
    func there(in scope: String = "Data-platform") -> [String] {
        app.change { state in
            state.tasks.filter { $0.project == scope }.sorted { $0.title < $1.title }.map { task in
                let time = task.time.map { "\($0.day) \($0.start) \($0.minutes) \($0.kind)" }.sorted()
                return ([task.title, task.status] + task.links + time).joined(separator: " | ")
            }
        }
    }

    /// Nothing of nine's day and the four before waits for him in Time review.
    func expectNothingWaits(sourceLocation: SourceLocation = #_sourceLocation) throws {
        for day in 0 ..< 5 {
            let rows = try desk.review(day: at(Double(day) * -1440)).rows.filter { $0.pendingAction != nil }
            // Plain text, since a failure prints all of what it compared.
            let waiting = rows.map { $0.issue?.key ?? "none" }
            #expect(waiting.isEmpty, sourceLocation: sourceLocation)
        }
    }
}

extension OwnTaskMove {
    /// What it counted, or `nil` in any other stage.
    var plan: Plan? {
        if case let .ready(plan) = stage {
            return plan
        }
        return nil
    }

    /// The worklogs that failed and the titles that wait, once it ended, or `nil` before.
    var outcome: String? {
        rest.map { "\($0.failures) failed, \($0.waiting) wait" }
    }

    /// What it left to do, once it ended, or `nil` before.
    var rest: Rest? {
        if case let .moved(rest) = stage {
            return rest
        }
        return nil
    }

    /// Why it stopped, or `nil`.
    var error: (any Error)? {
        if case let .failed(error) = stage {
            return error
        }
        return nil
    }
}

/// The stand-in, which answers no more from its `count`th call on, as when
/// this app or that one quits: the call did nothing, or, `isLost`, it took
/// effect and only its answer is missing. The `hello` before each call does
/// not count, since a cut there is one before that call.
final class CutTasksApp: TasksAppCalling {
    private let app: StandInTasksApp
    private let isLost: Bool
    private let left: Mutex<Int>

    init(_ app: StandInTasksApp, atCall count: Int, isLost: Bool) {
        self.app = app
        self.isLost = isLost
        left = Mutex(count)
    }

    /// Whether every call was answered.
    var isWhole: Bool {
        left.withLock { $0 > 0 }
    }

    func answer(to call: Data) async throws -> Data {
        let isHello = try JSONDecoder().decode(StandInCall.self, from: call).operation == "hello"
        let left = left.withLock { left in
            left -= isHello && left > 0 ? 0 : 1
            return left
        }
        guard left <= 0 else { return try await app.answer(to: call) }
        if left == 0, isLost {
            _ = try await app.answer(to: call)
            throw IssueTrackerError.noAnswer
        }
        throw IssueTrackerError.unreachable
    }
}
