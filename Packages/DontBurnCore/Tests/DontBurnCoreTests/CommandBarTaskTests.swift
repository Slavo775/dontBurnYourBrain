@testable import DontBurnCore
import Foundation
import Testing

// Card #211: the command bar's starts on own tasks, see
// ``BarCommand/addingTaskStarts(for:in:to:dayOff:)``. The words after a
// workspace and an optional length name an open task of its tracked
// projects by its whole reference or by a title that holds them, in any
// case: up to three, those by reference first. A Jira key that works comes
// first, a refused one after the task rows, then the start without an
// issue, which ⌘ Return takes. A command from outside reads as before.

// MARK: - Matching

@Test func `a task matches by its whole reference or by a title that holds the text, in any case`() throws {
    let desk = try TaskStartDesk()
    let (acme, globex) = (desk.desk.acme, desk.desk.globex)
    let retry = [taskStart(globex, 45, on: desk.retry), startWithout(globex, 45)]

    #expect(desk.barRows("glo retry") == retry)
    #expect(desk.barRows("Globex NIGHTLY Imp") == retry)
    #expect(desk.barRows("ac foot") == [taskStart(acme, 60, on: desk.footer), startWithout(acme, 60)])
    #expect(desk.barRows("glo https://EXAMPLE.com/tickets/42")
        == [taskStart(globex, 45, on: desk.schema), startWithout(globex, 45)])
    // A reference matches whole: part of one names no task, and the key reads as today.
    #expect(desk.barRows("glo glx-10") == desk.commandRows("glo glx-10"))
    #expect(desk.barRows("glo tickets") == [])
    // Only the workspace's own projects are read.
    #expect(desk.barRows("ac retry") == [])
}

@Test func `at most three tasks, by reference first, each project's by title in the projects' order`() throws {
    let desk = try TaskStartDesk()
    let globex = desk.desk.globex
    let alpha = try desk.tasks.task("Alpha import", in: desk.dataPlatform)
    let beta = try desk.tasks.task("Beta import", in: desk.dataPlatform)
    let zeta = try desk.tasks.task("Zeta", reference: "IMPORT", in: desk.dataPlatform)

    #expect(desk.barRows("glo import") == [
        taskStart(globex, 45, on: zeta), taskStart(globex, 45, on: alpha), taskStart(globex, 45, on: beta),
        startWithout(globex, 45),
    ])
    #expect(BarCommand.taskStartLimit == 3)

    let acme = desk.desk.acme
    let mobile = try desk.tasks.task("A footer for the app", in: desk.tasks.issues.mobileApp)
    #expect(desk.barRows("ac footer") == [
        taskStart(acme, 60, on: desk.footer), taskStart(acme, 60, on: mobile), startWithout(acme, 60),
    ])
}

@Test func `a done task is never offered, and a reopened one is again`() throws {
    let desk = try TaskStartDesk()
    let globex = desk.desk.globex
    #expect(desk.barRows("glo staging") == [])
    #expect(desk.barRows("glo GLX-97") == desk.commandRows("glo GLX-97"))

    try desk.tasks.roster.mark(desk.staging, as: .open)
    #expect(desk.barRows("glo staging") == [taskStart(globex, 45, on: desk.staging), startWithout(globex, 45)])
}

@Test func `no task is offered for a project whose time is not tracked, an archived project or an archived workspace`(
) throws {
    let desk = try TaskStartDesk()
    desk.dataPlatform.isTimeTracked = false
    #expect(desk.barRows("glo retry") == [])
    desk.dataPlatform.isTimeTracked = true

    desk.dataPlatform.isArchived = true
    #expect(desk.barRows("glo retry") == [])
    desk.dataPlatform.isArchived = false

    desk.desk.globex.isArchived = true
    #expect(desk.barRows("globex retry") == [])
}

// MARK: - The length

@Test func `a typed length starts the task for that long, none the default, and a lone length names no task`() throws {
    let desk = try TaskStartDesk()
    let globex = desk.desk.globex
    #expect(desk.barRows("glo 25 tidy") == [taskStart(globex, 25, on: desk.dashboards), startWithout(globex, 25)])
    #expect(desk.barRows("glo 1h 30 tidy") == [taskStart(globex, 90, on: desk.dashboards), startWithout(globex, 90)])
    #expect(desk.barRows("glo tidy") == [taskStart(globex, 45, on: desk.dashboards), startWithout(globex, 45)])
    #expect(desk.barRows("glo 25h tidy") == [
        BarResult(.start(globex, minutes: 1500, issue: .task(desk.dashboards)), refusal: .blockTooLong),
        BarResult(.startWithoutIssue(globex, minutes: 1500), refusal: .blockTooLong),
    ])

    try desk.tasks.task("Upgrade to 25", in: desk.dataPlatform)
    #expect(desk.barRows("glo 25") == desk.commandRows("glo 25"))
    #expect(desk.barRows("glo 25") == [BarResult(.start(globex, minutes: 25))])
    #expect(desk.barRows("glo") == desk.commandRows("glo"))
}

@Test func `a task's start asks first while its workspace is off, and its start without the issue too`() throws {
    let desk = try TaskStartDesk()
    let globex = desk.desk.globex
    let off = try dayOff(desk.desk, [globexAllDay])
    #expect(desk.barRows("glo retry", dayOff: off) == [
        taskStart(globex, 45, on: desk.retry, timeOff: .allDay), startWithout(globex, 45, timeOff: .allDay),
    ])
}

// MARK: - The order of the rows, and ⌘ Return

@Test func `a working Jira key comes first, then the task, then the start without an issue, command Return`() throws {
    let desk = try TaskStartDesk()
    let acme = desk.desk.acme
    let mirror = try desk.tasks.task("Mirror the checkout loop", reference: "ACM-412", in: desk.webShop)

    let results = desk.barRows("ac ACM-412")
    #expect(results == [
        BarResult(.start(acme, minutes: 60, issue: .key("ACM-412", project: desk.webShop))),
        taskStart(acme, 60, on: mirror),
        startWithout(acme, 60),
    ])
    for selected in results.indices {
        #expect(BarCommand.commandReturnRow(in: results, selected: selected) == 2, "\(selected)")
    }
}

@Test func `a refused Jira key follows the task rows, and command Return takes the start without an issue`() throws {
    let desk = try TaskStartDesk()
    let globex = desk.desk.globex
    let before = desk.commandRows("glo GLX-101")
    try #require(before.count == 2)
    #expect(before[0].refusal != nil)

    let results = desk.barRows("glo GLX-101")
    #expect(results == [taskStart(globex, 45, on: desk.retry), before[0], startWithout(globex, 45)])
    for selected in results.indices {
        #expect(BarCommand.commandReturnRow(in: results, selected: selected) == 2, "\(selected)")
    }
    // With no task to name, the refused key reads as today.
    #expect(desk.barRows("glo GLX-555") == desk.commandRows("glo GLX-555"))
}

@Test func `command Return from any of several task rows takes the start without an issue`() throws {
    let desk = try TaskStartDesk()
    let results = desk.barRows("glo import")
    try #require(results.count == 3)
    for selected in results.indices {
        #expect(BarCommand.commandReturnRow(in: results, selected: selected) == 2, "\(selected)")
    }
}

// MARK: - When the part is missing

@Test(arguments: ["glo retry", "glo GLX-101", "ac foot", "glo 25 tidy", "ac ACM-412", "glo import", "ac 2h", "p", ""])
func `with no project using own tasks the bar's rows are today's`(text: String) throws {
    let desk = try TaskStartDesk()
    try desk.switchOwnTasksOff()
    #expect(desk.barRows(text) == desk.commandRows(text))
}

// MARK: - A command from outside

@Test(arguments: ["glo retry", "globex tidy", "glo GLX-101", "glo glx-101", "ac foot", "glo 25 retry", "ac 2h ACM-412"])
func `a command from outside reads a text that names a task exactly as with no own tasks`(text: String) throws {
    let desk = try TaskStartDesk()
    try desk.tasks.task("Mirror the checkout loop", reference: "ACM-412", in: desk.webShop)
    func outcome() -> Result<BarAction, OutsideRefusal> {
        Result { () throws(OutsideRefusal) -> BarAction in
            try OutsideCommand.action(
                for: text, in: .working, workspaces: desk.desk.workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15,
            )
        }
    }
    let withTasks = outcome()
    if case let .success(.start(_, _, .task(task)?)) = withTasks {
        Testing.Issue.record("started on the task \(task.title)")
    }

    try desk.switchOwnTasksOff()
    #expect(withTasks == outcome())
}

@Test func `from outside a task's title is still no match, and its reference still a refused key`() throws {
    let desk = try TaskStartDesk()
    func action(_ text: String) throws(OutsideRefusal) -> BarAction {
        try OutsideCommand.action(
            for: text, in: .idle, workspaces: desk.desk.workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15,
        )
    }
    let refusal = try #require(desk.commandRows("glo GLX-101").first?.refusal)
    #expect(throws: OutsideRefusal.noMatch) { try action("glo retry") }
    #expect(throws: OutsideRefusal.noMatch) { try action("ac foot") }
    #expect(throws: OutsideRefusal.refused(refusal)) { try action("glo GLX-101") }
}
