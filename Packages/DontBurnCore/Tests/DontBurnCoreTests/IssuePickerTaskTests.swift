@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #211: the block's issue picker for a project that uses own tasks. Its
// open tasks follow the tracker's parts in a Tasks part, filtered on their
// title or reference, and "New task…" ends the list. The New task page makes
// an open task in the picker's project and picks it. Without own tasks, with
// no project, or for a project whose time is not tracked, the picker is today's.

/// Each line of `picker`, as ``IssuePicker/lines`` reads it, with an own task by its title.
@MainActor
private func lines(_ picker: IssuePicker) -> [String] {
    zip(picker.rows, picker.lines).map { row, line in
        if case let .issue(issue) = row, issue.trackerKind == .ownTasks {
            "task \(issue.title)"
        } else {
            line
        }
    }
}

/// A picker for a block naming `project`, with the sample Jira as its tracker when `tracker` is given.
@MainActor
private func picker(
    for project: Project?, current: DontBurnCore.Issue? = nil, earlier: [DontBurnCore.Issue] = [],
    tracker: (any IssueTracking)? = nil, offersIssues: Bool = true,
) -> IssuePicker {
    IssuePicker(
        title: project?.name ?? "Globex", current: current, earlier: earlier,
        tracker: tracker.map { IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success($0)) },
        clock: SkippingClock(), offersIssues: offersIssues, taskProject: project,
    )
}

// MARK: - The Tasks part

@MainActor
@Test func `a project with own tasks alone lists its open tasks by title in a Tasks part, then New task`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform)
    #expect(picker.taskProject === desk.dataPlatform)
    #expect(lines(picker) == [
        "#tasks", "task Retry the nightly import", "task Tidy the import dashboards",
        "task Write up the warehouse schema", "new task",
    ])
    #expect(picker.rows.last?.isChoosable == true)
}

@MainActor
@Test func `typed text filters the tasks on their title or reference, and New task stays last`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform)

    picker.text = "import"
    #expect(lines(picker) == ["#tasks", "task Retry the nightly import", "task Tidy the import dashboards", "new task"])
    picker.text = "TICKETS"
    #expect(lines(picker) == ["#tasks", "task Write up the warehouse schema", "new task"])
    // The done task is not listed.
    picker.text = "staging"
    #expect(lines(picker) == ["no match", "new task"])
}

@MainActor
@Test func `a task that is the current or an earlier issue is not listed again under Tasks`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform, current: desk.retry.issue, earlier: [desk.dashboards.issue])
    #expect(lines(picker) == [
        "#current", "take \(desk.retry.id.uuidString) off",
        "#earlier", "task Tidy the import dashboards",
        "#tasks", "task Write up the warehouse schema",
        "new task",
    ])
}

@MainActor
@Test func `with Jira and own tasks the Jira parts come first, then Tasks, then New task`() async throws {
    let desk = try TaskStartDesk()
    let timeout = SampleData.otherIssues[0]
    let picker = picker(for: desk.webShop, earlier: [timeout], tracker: SampleIssueTracker())
    await picker.loadAssigned()

    let assigned = SampleData.issues.map(\.key).filter { $0 != timeout.key }
    #expect(lines(picker) == ["#earlier", timeout.key, "#assigned"] + assigned + [
        "#tasks", "task Update the footer links", "new task",
    ])

    picker.text = "footer"
    await picker.search()
    #expect(lines(picker) == ["#tasks", "task Update the footer links", "new task"])
}

// MARK: - When the part is missing

@MainActor
@Test func `without own tasks the picker is today's, with no Tasks part and no New task`() throws {
    let desk = try TaskStartDesk()
    try desk.switchOwnTasksOff()
    let projects: [(Project, SampleIssueTracker?)] = [(desk.dataPlatform, nil), (desk.webShop, SampleIssueTracker())]
    for (project, tracker) in projects {
        for text in ["", "import", "footer", "GLX-101"] {
            let withProject = picker(for: project, tracker: tracker)
            let today = IssuePicker(
                title: project.name, current: nil, earlier: [],
                tracker: tracker.map { IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success($0)) },
                clock: SkippingClock(),
            )
            withProject.text = text
            today.text = text
            #expect(withProject.taskProject == nil)
            #expect(withProject.rows == today.rows, "\(project.name) \(text)")
            #expect(!withProject.rows.contains(.newTask))
        }
    }
}

@MainActor
@Test func `a block with no project gets today's picker`() {
    let picker = picker(for: nil)
    picker.text = "retry"
    #expect(picker.taskProject == nil)
    #expect(lines(picker) == ["no match"])
}

@MainActor
@Test func `a project whose time is not tracked gets only the current issue's actions, even with own tasks`() throws {
    let desk = try TaskStartDesk()
    let reading = desk.tasks.issues.reading
    reading.usesOwnTasks = true
    let task = try desk.tasks.task("Read the release notes", in: reading)
    let picker = picker(for: reading, current: task.issue, offersIssues: false)
    picker.text = "release"
    #expect(picker.taskProject == nil)
    #expect(lines(picker) == ["#current", "take \(task.id.uuidString) off"])
}

// MARK: - New task

@MainActor
@Test func `new task opens its page with the typed text as the title, and Back makes nothing`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.webShop)
    picker.text = "  Fix the cart badge \n"
    let footer = IssuePicker.Row.issue(desk.footer.issue)
    #expect(picker.choose(footer) == footer)
    #expect(picker.newTask == nil)

    #expect(picker.choose(.newTask) == nil)
    #expect(picker.newTask == IssuePicker.NewTask(title: "Fix the cart badge"))
    #expect(picker.newTask?.reference == "")

    picker.closeNewTask()
    #expect(picker.newTask == nil)
    #expect(desk.webShop.openTasks.map(\.title) == ["Update the footer links"])
    #expect(try picker.addNewTask() == nil)
}

@MainActor
@Test func `add makes an open task in the picker's project, one-line, with the reference and no note, and picks it`(
) throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.webShop)
    picker.text = "Fix the cart"
    _ = picker.choose(.newTask)
    picker.newTask?.title = " Fix the cart\nbadge  "
    picker.newTask?.reference = " WEB-7 "

    let row = try picker.addNewTask()

    let made = try #require(desk.webShop.openTasks.first { $0.reference == "WEB-7" })
    #expect(made.title == "Fix the cart badge")
    #expect(made.note == "")
    #expect(made.state == .open)
    #expect(made.project === desk.webShop)
    #expect(row == .issue(made.issue))
    #expect(picker.newTask == nil)
    // Saved at once, so it stays when what the picker was for is cancelled.
    let stored = try ModelContext(desk.desk.container).fetch(FetchDescriptor<OwnTask>())
    #expect(stored.count { $0.id == made.id } == 1)
    #expect(desk.dataPlatform.openTasks.count == 3)
}

@MainActor
@Test func `a blank title is refused, the page stays and says why, and a title typed then adds the task`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform)
    picker.text = "   "
    _ = picker.choose(.newTask)
    #expect(picker.newTask?.title == "")

    #expect(throws: OwnTaskError.emptyTitle) { try picker.addNewTask() }
    #expect(picker.newTask?.refusal == .emptyTitle)
    #expect(desk.dataPlatform.openTasks.count == 3)

    picker.newTask?.title = "Fix the importer"
    let row = try picker.addNewTask()
    let made = try #require(desk.dataPlatform.openTasks.first { $0.title == "Fix the importer" })
    #expect(made.reference == nil)
    #expect(row == .issue(made.issue))
    #expect(picker.newTask == nil)
}

@MainActor
@Test func `a picker with no task project has no New task page`() throws {
    let desk = try TaskStartDesk()
    try desk.switchOwnTasksOff()
    let picker = picker(for: desk.webShop)
    picker.text = "Fix the cart badge"
    #expect(picker.choose(.newTask) == nil)
    #expect(picker.newTask == nil)
    #expect(try picker.addNewTask() == nil)
}

@MainActor
@Test func `a task made on Web shop's picker links to a running block with no account, beside Jira`() throws {
    let desk = try TaskStartDesk()
    try desk.engine.start(desk.desk.acme, project: desk.webShop, issue: issue412, at: at(0))
    let picker = picker(for: desk.webShop, current: issue412, tracker: SampleIssueTracker())
    picker.text = "Fix the cart badge"
    _ = picker.choose(.newTask)
    guard case let .issue(issue)? = try picker.addNewTask() else {
        Testing.Issue.record("no task was picked")
        return
    }

    try desk.engine.changeIssue(to: issue, at: at(10))

    let block = try #require(try desk.engine.runningBlock())
    #expect(block.issueLink?.issue == issue)
    #expect(block.issueLink?.trackerKind == .ownTasks)
    #expect(block.issueLink?.trackerAccount == nil)
    let all = try entries(desk.context)
    #expect(all.map(\.issueLink?.key) == ["ACM-412", issue.key])
    #expect(all.first?.issueLink?.trackerAccount === desk.tasks.issues.jira)
    #expect(all.map(\.end) == [at(10), nil])
}

// MARK: - A typed reference (the owner's decision of 18 Dec)

@MainActor
@Test func `with no tracker a task's whole reference in any case lists the task first and selected, above the key`(
) throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform)
    for typed in ["GLX-101", "glx-101", "  Glx-101 "] {
        picker.text = typed
        #expect(lines(picker) == ["task Retry the nightly import", "use GLX-101", "new task"], "\(typed)")
        #expect(picker.selectedRow == .issue(desk.retry.issue), "\(typed)")
    }
    // An address names no key, so the task stands alone.
    picker.text = "https://example.com/tickets/42"
    #expect(lines(picker) == ["task Write up the warehouse schema", "new task"])
    // Part of a reference moves nothing ahead: the task stays under Tasks.
    picker.text = "GLX-10"
    #expect(lines(picker) == ["use GLX-10", "#tasks", "task Retry the nightly import", "new task"])
}

@MainActor
@Test func `two open tasks with the typed reference both come first, by title, and a done one not at all`() throws {
    let desk = try TaskStartDesk()
    let alert = try desk.tasks.task("Alert on a failed import", reference: "glx-101", in: desk.dataPlatform)
    let picker = picker(for: desk.dataPlatform)
    picker.text = "GLX-101"
    #expect(lines(picker) == [
        "task Alert on a failed import", "task Retry the nightly import", "use GLX-101", "new task",
    ])
    #expect(picker.selectedRow == .issue(alert.issue))

    // Set up the staging database, GLX-97, is done.
    picker.text = "GLX-97"
    #expect(lines(picker) == ["use GLX-97", "new task"])
}

@MainActor
@Test func `a title that holds the typed key does not move ahead of the typed key`() throws {
    let desk = try TaskStartDesk()
    try desk.tasks.task("Fix GLX-200 retries", in: desk.dataPlatform)
    let picker = picker(for: desk.dataPlatform)
    picker.text = "GLX-200"
    #expect(lines(picker) == ["use GLX-200", "#tasks", "task Fix GLX-200 retries", "new task"])
    guard case .use? = picker.selectedRow else {
        Testing.Issue.record("the typed key is not selected")
        return
    }
}

@MainActor
@Test func `with a tracker account the typed key stays first and the task under Tasks, as the bar puts Jira first`(
) async throws {
    let desk = try TaskStartDesk()
    try desk.tasks.task("Mirror the checkout loop", reference: "ACM-412", in: desk.webShop)
    let picker = picker(for: desk.webShop, tracker: SampleIssueTracker())
    await picker.loadAssigned()
    picker.text = "acm-412"
    await picker.search()

    #expect(lines(picker) == ["use ACM-412", "#tasks", "task Mirror the checkout loop", "new task"])
    guard case let .use(issue)? = picker.selectedRow else {
        Testing.Issue.record("the typed key is not selected")
        return
    }
    #expect(issue.key == "ACM-412")
}

@MainActor
@Test func `the current task's reference typed lists that task first, and nothing typed is as before`() throws {
    let desk = try TaskStartDesk()
    let picker = picker(for: desk.dataPlatform, current: desk.retry.issue)
    #expect(lines(picker) == [
        "#current", "take \(desk.retry.id.uuidString) off",
        "#tasks", "task Tidy the import dashboards", "task Write up the warehouse schema",
        "new task",
    ])

    picker.text = "GLX-101"
    #expect(lines(picker) == ["task Retry the nightly import", "use GLX-101", "new task"])
    #expect(picker.selectedRow == .issue(desk.retry.issue))
}
