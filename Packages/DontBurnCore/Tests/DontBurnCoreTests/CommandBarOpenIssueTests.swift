@testable import DontBurnCore
import Foundation
import Testing

// Card #277: the command bar's starts on the open tasks of the Tasks app, by
// their number or by a part of their title. The tasks are the stand-in's,
// read once. Globex's Data platform takes its tasks from Globex API, and
// Acme's Web shop is on Jira.

/// The review desk of ``TasksAppDesk``, with the bar's rows over the open tasks read from the stand-in.
@MainActor
private struct BarDesk {
    let tasks: TasksAppDesk
    let open = OpenIssueList()

    init() async throws {
        tasks = try TasksAppDesk()
        await read()
    }

    func read() async {
        // The stand-in's account always names its folder, so the adapter can be made.
        let tracker = try? tasks.app.tracker()
        await open.read(tracker.map { [(tasks.account.id, $0)] } ?? [])
    }

    var desk: Desk {
        tasks.desk.issues.desk
    }

    /// The bar's rows for `text` before the starts on tasks are put in.
    func commandRows(_ text: String) -> [BarResult] {
        BarCommand.commands(for: text, in: desk.workspaces).flatMap {
            $0.results(in: .idle, dueBreakMinutes: nil, lastBreakMinutes: 15)
        }
    }

    func rows(_ text: String) -> [BarResult] {
        BarCommand.addingTaskStarts(for: text, in: desk.workspaces, open: open.entries, to: commandRows(text))
    }

    /// The start of Globex for `minutes` on its one open task.
    func start(_ minutes: Int) -> BarResult {
        BarResult(.start(
            desk.globex, minutes: minutes, issue: .open(TasksAppDesk.nightlyImport, project: tasks.project),
        ))
    }
}

// MARK: - Matching

@MainActor
@Test func `a task starts by its number or a part of its title, at a typed length or the default`() async throws {
    let desk = try await BarDesk()
    let globex = desk.desk.globex

    #expect(desk.rows("glo T-5") == [desk.start(45), startWithout(globex, 45)])
    #expect(desk.rows("glo 2h t-5") == [desk.start(120), startWithout(globex, 120)])
    #expect(desk.rows("glo 1h 30 Nightly IMP") == [desk.start(90), startWithout(globex, 90)])
    #expect(desk.rows("glo import") == [desk.start(45), startWithout(globex, 45)])
    // Nothing is asked while he types.
    #expect(desk.tasks.app.operations == ["stamp", "list"])

    let named = try #require(desk.rows("glo T-5").first.flatMap { result -> BarIssue? in
        guard case let .start(_, _, issue) = result.action else { return nil }
        return issue
    }?.named)
    #expect(named.project === desk.tasks.project)
    #expect(named.issue == TasksAppDesk.nightlyImport)
}

@MainActor
@Test func `a bare number is a task's after a length, and under 60 that block comes first`() async throws {
    let desk = try await BarDesk()
    let globex = desk.desk.globex
    desk.tasks.app.change { $0.tasks.append(StandInTask(id: "T-412", title: "Retry", project: "globex-api")) }
    await desk.read()
    let retry = BarResult(.start(globex, minutes: 120, issue: .open(
        DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-412", title: "Retry"), project: desk.tasks.project,
    )))

    #expect(desk.rows("glo 45m 5") == [desk.start(45), startWithout(globex, 45)])
    #expect(desk.rows("glo 2h 5") == desk.commandRows("glo 2h 5") + [desk.start(120), startWithout(globex, 120)])
    #expect(desk.commandRows("glo 2h 5") == [BarResult(.start(globex, minutes: 125))])
    #expect(desk.rows("glo 2h 412") == [retry, startWithout(globex, 120)] + desk.commandRows("glo 2h 412"))
    // Without a length it is one, and a number no open task has names none.
    #expect(desk.rows("glo 5") == desk.commandRows("glo 5"))
    #expect(desk.rows("glo 2h 77") == desk.commandRows("glo 2h 77"))
}

@MainActor
@Test func `with a Jira project a bare number stays Jira's, and T-1 is the task alone`() async throws {
    let desk = try await BarDesk()
    let acme = desk.desk.acme
    let mobile = desk.tasks.desk.issues.mobileApp
    mobile.useTracker(desk.tasks.account)
    mobile.trackerScope = "acme-web"
    let footer = BarResult(.start(acme, minutes: 120, issue: .open(TasksAppDesk.footer, project: mobile)))

    #expect(desk.rows("ac 2h T-1") == [footer, startWithout(acme, 120)])
    #expect(desk.rows("ac 2h footer") == [footer, startWithout(acme, 120)])
    #expect(desk.rows("ac 90m 1") == desk.commandRows("ac 90m 1"))
    // Done there, so it is no open task, and the key reads as today.
    #expect(desk.rows("ac T-4") == desk.commandRows("ac T-4"))
}

@MainActor
@Test func `a task that no project of the workspace takes, or more than one, says so`() async throws {
    let desk = try await BarDesk()
    let globex = desk.desk.globex
    let elsewhere = BarResult(
        .start(globex, minutes: 45, issue: .refused(.noProjectForIssue(key: "T-1"))),
        refusal: .noProjectForIssue(key: "T-1"),
    )

    #expect(desk.rows("glo T-1") == [elsewhere, startWithout(globex, 45)])
    // Its title names nothing there, and Personal is not on the Tasks app at all.
    #expect(desk.rows("glo footer").isEmpty)
    #expect(desk.rows("pers T-1") == desk.commandRows("pers T-1"))

    let second = Project(name: "Reports", workspace: globex, sortOrder: 9)
    desk.tasks.context.insert(second)
    second.useTracker(desk.tasks.account)
    second.trackerScope = "globex-api"
    let refusal = BarRefusal.severalProjectsForIssue(key: "T-5")
    let twice = BarResult(.start(globex, minutes: 45, issue: .refused(refusal)), refusal: refusal)
    #expect(desk.rows("glo T-5") == [twice, startWithout(globex, 45)])
    #expect(desk.rows("glo import") == [twice, startWithout(globex, 45)])

    // One without a scope takes tasks from everywhere, but gives way to the one that names the place.
    second.trackerScope = nil
    #expect(desk.rows("glo T-5") == [desk.start(45), startWithout(globex, 45)])
    let footer = BarResult(.start(globex, minutes: 45, issue: .open(TasksAppDesk.footer, project: second)))
    #expect(desk.rows("glo T-1") == [footer, startWithout(globex, 45)])
}

@MainActor
@Test func `own tasks come before them, and three starts at most`() async throws {
    let desk = try await BarDesk()
    let globex = desk.desk.globex
    desk.tasks.app.change { state in
        state.tasks += (6 ... 8).map { StandInTask(id: "T-\($0)", title: "Import \($0)", project: "globex-api") }
    }
    await desk.read()
    desk.tasks.project.usesOwnTasks = true
    let own = try OwnTaskRoster(context: desk.tasks.context).create(title: "Import notes", in: desk.tasks.project)

    let rows = desk.rows("glo import")

    #expect(rows.count == 4)
    #expect(rows.first == taskStart(globex, 45, on: own))
    #expect(rows.dropFirst().first == desk.start(45))
}

// MARK: - From outside, and without the app

@MainActor
@Test(arguments: ["glo T-5", "glo 2h T-5", "glo import", "glo 45m 5"])
func `a command from outside starts on no task, and the bar without the app is today's`(text: String) async throws {
    let desk = try await BarDesk()
    let outside = Result { () throws(OutsideRefusal) -> BarAction in
        try OutsideCommand.action(
            for: text, in: .idle, workspaces: desk.desk.workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15,
        )
    }
    if case let .success(.start(_, _, issue?)) = outside {
        Testing.Issue.record("started on \(issue)")
    }

    desk.tasks.app.fail("hello")
    await desk.read()
    #expect(desk.open.entries.isEmpty)
    #expect(desk.rows(text) == desk.commandRows(text))
}

// MARK: - Keeping them at hand

@MainActor
@Test func `the tasks are read again only when something changed there`() async throws {
    let desk = try await BarDesk()
    #expect(desk.open.entries.map(\.issue.key) == ["T-2", "T-3", "T-1", "T-5"])
    #expect(desk.open.entries.map(\.scope) == ["acme-web", "acme-web", "acme-web", "globex-api"])

    await desk.read()
    #expect(desk.tasks.app.operations == ["stamp", "list", "stamp"])
    #expect(desk.open.entries.count == 4)

    desk.tasks.app.change { $0.tasks[0].status = "done" }
    await desk.read()
    #expect(desk.tasks.app.operations.suffix(2) == ["stamp", "list"])
    #expect(desk.open.entries.map(\.issue.key) == ["T-2", "T-3", "T-5"])

    // Out of reach it offers none, and reads them all once it is back.
    desk.tasks.app.fail("stamp")
    await desk.read()
    #expect(desk.open.entries.isEmpty)
    await desk.read()
    #expect(desk.open.entries.count == 3)

    // With the account gone nothing is left.
    await desk.open.read([])
    #expect(desk.open.entries.isEmpty)
}
