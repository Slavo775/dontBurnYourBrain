@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #277: "New task…" for a project on the Tasks app creates the task
// there and picks it, from a picker and from Proposed. The Tasks app is the
// stand-in in memory.

/// A picker for Data platform with the stand-in as its tracker, whose New task page is open with `typed`.
@MainActor
private func picker(_ desk: TasksAppDesk, typed: String) throws -> IssuePicker {
    let tracker = try desk.app.tracker(project: "globex-api")
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: [],
        tracker: IssuePicker.Tracker(name: "Tasks app", kind: .tasksApp, adapter: .success(tracker)),
        clock: SkippingClock(), taskProject: desk.project,
    )
    picker.text = typed
    #expect(picker.rows.last == .newTask)
    #expect(picker.choose(.newTask) == nil)
    return picker
}

// MARK: - In the picker

@MainActor
@Test func `a new task is created in the project's place there, and picked`() async throws {
    let desk = try TasksAppDesk()
    let picker = try picker(desk, typed: " Import skips the last row ")
    #expect(picker.newTask?.title == "Import skips the last row")

    let row = await picker.createNewTask()

    let made = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Import skips the last row")
    #expect(row == .issue(made))
    #expect(picker.newTask == nil)
    let task = desk.app.change { $0.tasks[5] }
    #expect(task.project == "globex-api")
    #expect(task.status == "todo")
    #expect(task.links.isEmpty && task.brief.isEmpty)
    // It is no own task.
    #expect(try desk.context.fetchCount(FetchDescriptor<OwnTask>()) == 0)
}

@MainActor
@Test(arguments: [
    ("ACM-412", true), ("https://acme.example/browse/ACM-412", true), ("#31", false), ("1234", false),
    ("T-5", false), ("see the mail of Monday", false), ("http://acme.example/1", false),
])
func `a ticket's key or address goes there as a link, any other reference into the text`(
    reference: String, isLink: Bool,
) async throws {
    let desk = try TasksAppDesk()
    let picker = try picker(desk, typed: "Import skips the last row")
    picker.newTask?.reference = " \(reference) "

    _ = await picker.createNewTask()

    let task = desk.app.change { $0.tasks[5] }
    #expect(task.links == (isLink ? [reference] : []))
    #expect(task.brief == (isLink ? "" : reference))
}

@MainActor
@Test func `an answer that was lost keeps what he typed, and asked again there is one task`() async throws {
    let desk = try TasksAppDesk()
    let picker = try picker(desk, typed: "Import skips the last row")
    picker.newTask?.reference = "ACM-412"
    desk.app.loseAnswer(to: "create")

    #expect(await picker.createNewTask() == nil)
    #expect(picker.newTask?.refusal == .notCreated)
    #expect(picker.newTaskError as? IssueTrackerError == .noAnswer)
    #expect(picker.newTask?.title == "Import skips the last row")
    #expect(picker.newTask?.reference == "ACM-412")
    #expect(picker.newTask?.isBeingAdded == false)

    let row = await picker.createNewTask()
    #expect(row == .issue(DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Import skips the last row")))
    #expect(desk.app.change { $0.tasks.count } == 6)

    // One call each time, as nothing he typed changed.
    #expect(desk.app.operations == ["create", "create"])

    // Another opening of the page is another task, even with the same words.
    picker.text = "Import skips the last row"
    _ = picker.choose(.newTask)
    _ = await picker.createNewTask()
    #expect(desk.app.change { $0.tasks.count } == 7)
}

@MainActor
@Test func `after an answer that was lost, the one task has the title he typed since`() async throws {
    let desk = try TasksAppDesk()
    let picker = try picker(desk, typed: "Import skips the last row")
    desk.app.loseAnswer(to: "create")
    #expect(await picker.createNewTask() == nil)

    picker.newTask?.title = "Import skips every last row"
    let row = await picker.createNewTask()

    let made = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Import skips every last row")
    #expect(row == .issue(made))
    #expect(desk.app.change { $0.tasks.dropFirst(5).map(\.title) } == ["Import skips every last row"])
}

@MainActor
@Test func `a blank title asks nothing, and an app out of reach says why`() async throws {
    let desk = try TasksAppDesk()
    let picker = try picker(desk, typed: "  ")
    #expect(await picker.createNewTask() == nil)
    #expect(picker.newTask?.refusal == .emptyTitle)
    #expect(desk.app.calls.isEmpty)

    picker.newTask?.title = "Import skips the last row"
    desk.app.change { $0.isAllowed = false }
    #expect(await picker.createNewTask() == nil)
    #expect(picker.newTaskError as? TasksAppError == .disconnected)
    #expect(picker.newTask?.title == "Import skips the last row")
}

@MainActor
@Test func `with own tasks on, new task makes an own task, and a tracker that creates none offers none`() throws {
    let desk = try TasksAppDesk()
    desk.project.usesOwnTasks = true
    let own = try picker(desk, typed: "Read the release notes")
    #expect(own.taskProject === desk.project)
    _ = try own.addNewTask()
    #expect(desk.project.openTasks.map(\.title) == ["Read the release notes"])
    #expect(desk.app.calls.isEmpty)

    let jira = IssuePicker.Tracker(name: "Acme", kind: .jira, adapter: .success(SampleIssueTracker()))
    let shop = IssuePicker(
        title: "Web shop", current: nil, earlier: [], tracker: jira, clock: SkippingClock(),
        taskProject: desk.desk.issues.webShop,
    )
    #expect(!shop.addsTasks)
    #expect(!shop.rows.contains(.newTask))
}

// MARK: - From Proposed

@Test func `time under a summary is offered a new task of the tracker before an issue`() throws {
    let desk = try TasksAppDesk()
    let keepsTime = { (account: TrackerAccount) in account.kind.capabilities.contains(.keepTime) }
    let choices = { (project: Project) in
        ProposedTime.choices(
            summary: "Warehouse timeouts", number: .key("GLX-130"), in: project, keepsTime: keepsTime,
        )
    }

    #expect(choices(desk.project) == [.newTask(title: "Warehouse timeouts", reference: "GLX-130"), .issue])
    #expect(choices(desk.desk.issues.webShop) == [.issue])
}

// MARK: - The sample

@Test func `the sample Tasks app creates a task once for a draft, finds it and keeps its time`() async throws {
    let tracker = SampleData.tracker(for: .tasksApp)
    let before = try #require(try await tracker.openIssues(since: nil))
    let draft = IssueDraft(id: UUID(), title: " Import skips the last row ", reference: "")

    let made = try await tracker.createIssue(draft)
    #expect(made == DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-46", title: "Import skips the last row"))
    #expect(try await tracker.createIssue(draft) == made)
    #expect(try await tracker.issue(for: "t-46") == made)
    #expect(try await tracker.myIssues().last == made)

    let after = try #require(try await tracker.openIssues(since: before.mark))
    #expect(after.entries.count == before.entries.count + 1)
    #expect(try await tracker.openIssues(since: after.mark) == nil)
    let hour = WorklogDraft(seconds: 3600, start: nine, timeZone: prague.timeZone, comment: "")
    #expect(try await tracker.addWorklog(hour, to: "T-46").seconds == 3600)
}
