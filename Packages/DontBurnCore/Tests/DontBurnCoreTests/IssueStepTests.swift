@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #278: what the owner says of a block's task from the panel, that it is
// done or a note, and how it lands in the Tasks app, which is the stand-in in memory.

/// The review desk, whose engine runs the blocks, and what is said of their tasks.
@MainActor
struct StepDesk {
    let desk: TasksAppDesk
    let steps = IssueSteps()
    let engine: TimerEngine

    init() throws {
        desk = try TasksAppDesk()
        engine = TimerEngine(context: desk.context)
    }

    var workspace: Workspace {
        desk.desk.issues.desk.globex
    }

    /// A block on `issue` for Data platform, begun `start` minutes after nine.
    func start(_ issue: DontBurnCore.Issue? = TasksAppDesk.nightlyImport, at start: Double = 0) throws -> TimeBlock {
        try engine.start(workspace, minutes: 60, project: desk.project, issue: issue, at: at(start))
        return try #require(try engine.runningBlock())
    }

    /// Opens the form of `kind` for `block`.
    func open(_ kind: IssueStep.Kind, for block: TimeBlock) throws -> IssueStep {
        steps.open(kind, for: block) { _ in Result { try desk.app.tracker() } }
        return try #require(steps.open)
    }

    /// The task T-5 as it is there now.
    var task: StandInTask {
        desk.app.change { $0.tasks[4] }
    }
}

// MARK: - Done

@MainActor
@Test func `finishing sets the task to done with the whole text, and the block keeps running`() async throws {
    let desk = try StepDesk()
    let block = try desk.start()
    let line = "The import timed out on the last page.\n\n- raised the limit\n"
    let solution = String(repeating: line, count: 5000 / line.count + 1).trimmingCharacters(in: .newlines)
    #expect(solution.count > 4900)

    let form = try desk.open(.finish, for: block)
    form.text = "\n\(solution)\n"
    #expect(desk.desk.app.calls.isEmpty)
    await desk.steps.confirm()

    #expect(desk.task.status == "done")
    #expect(desk.task.solution == solution)
    #expect(desk.steps.open == nil)
    #expect(desk.steps.taken(on: block) === form)
    #expect(form.isFinished)
    #expect(try desk.engine.runningBlock() === block)
}

@MainActor
@Test func `finishing with no text asks for nothing more, and keeps the solution that is there`() async throws {
    let desk = try StepDesk()
    desk.desk.app.change { $0.tasks[4].solution = "Raised the limit." }
    let form = try desk.open(.finish, for: desk.start())
    form.text = " \n "
    #expect(form.canConfirm)
    await desk.steps.confirm()

    #expect(desk.task.status == "done")
    #expect(desk.task.solution == "Raised the limit.")
    #expect(desk.desk.app.operations == ["update"])
}

@MainActor
@Test func `a solution goes under the one that is there, once, also when the answer was lost`() async throws {
    let desk = try StepDesk()
    desk.desk.app.change { $0.tasks[4].solution = "Raised the limit.\n" }
    let form = try desk.open(.finish, for: desk.start())
    form.text = "Checked with the data of Monday."
    desk.desk.app.loseAnswer(to: "update")
    await desk.steps.confirm()

    #expect(form.error as? IssueTrackerError == .noAnswer)
    #expect(desk.steps.open === form)
    #expect(form.text == "Checked with the data of Monday.")
    #expect(desk.task.solution == "Raised the limit.\n\nChecked with the data of Monday.")

    await desk.steps.confirm()
    #expect(desk.steps.open == nil)
    #expect(desk.task.solution == "Raised the limit.\n\nChecked with the data of Monday.")
}

@MainActor
@Test func `a finished task goes back in progress with its solution, and is offered again`() async throws {
    let desk = try StepDesk()
    let block = try desk.start()
    let form = try desk.open(.finish, for: block)
    form.text = "Raised the limit."
    await desk.steps.confirm()
    #expect(desk.steps.offers(for: block).isEmpty)

    desk.desk.app.fail("update")
    await form.reopen()
    #expect(form.isFinished)
    #expect(form.reopenError as? IssueTrackerError == .unreachable)
    #expect(desk.task.status == "done")

    await form.reopen()
    #expect(!form.isFinished)
    #expect(form.reopenError == nil)
    #expect(desk.task.status == "doing")
    #expect(desk.task.solution == "Raised the limit.")
    #expect(desk.steps.taken(on: block) === form)
    #expect(desk.steps.offers(for: block) == [.finish, .note])
}

// MARK: - A note

@MainActor
@Test func `a note and a problem land on the task, over their lines, and only once confirmed`() async throws {
    let desk = try StepDesk()
    let block = try desk.start()
    var form = try desk.open(.note, for: block)
    #expect(!form.canConfirm)
    form.text = " \n"
    await desk.steps.confirm()
    #expect(desk.steps.open === form)
    #expect(desk.desk.app.calls.isEmpty)

    form.text = "Waits for the new export.\nAsk again on Monday."
    await desk.steps.confirm()
    #expect(desk.steps.taken(on: block) === form)
    #expect(desk.steps.offers(for: block) == [.finish, .note])

    form = try desk.open(.note, for: block)
    #expect(form.text.isEmpty)
    form.text = "The import dropped a row."
    form.isProblem = true
    await desk.steps.confirm()

    #expect(desk.task.comments.map(\.text) == [
        "Waits for the new export.\nAsk again on Monday.", "Problem: The import dropped a row.",
    ])
    #expect(desk.task.status == "todo")
}

@MainActor
@Test(arguments: [false, true])
func `a note whose answer was lost is not there twice`(isProblem: Bool) async throws {
    let desk = try StepDesk()
    let form = try desk.open(.note, for: desk.start())
    form.text = "The import dropped a row."
    form.isProblem = isProblem
    desk.desk.app.loseAnswer(to: "comment")
    await desk.steps.confirm()
    #expect(form.error as? IssueTrackerError == .noAnswer)
    // An agent writes on the task before he asks again.
    desk.desk.app.change { $0.tasks[4].comments.append(StandInComment(id: "c2", text: "Looked at it.", kind: "agent")) }

    await desk.steps.confirm()
    #expect(form.error == nil)
    #expect(desk.task.comments.map(\.kind) == ["owner", "agent"])
}

@MainActor
@Test func `a note that did not get there goes when he asks again, and so does another one after a lost answer`(
) async throws {
    let desk = try StepDesk()
    let form = try desk.open(.note, for: desk.start())
    form.text = "The import dropped a row."
    desk.desk.app.fail("comment", with: IssueTrackerError.noAnswer)
    await desk.steps.confirm()
    #expect(desk.task.comments.isEmpty)

    form.isProblem = true
    await desk.steps.confirm()
    #expect(desk.task.comments.map(\.text) == ["Problem: The import dropped a row."])
}

// MARK: - The form

@MainActor
@Test func `a form he left keeps its text for the same task, and says why it failed`() async throws {
    let desk = try StepDesk()
    let block = try desk.start()
    let form = try desk.open(.finish, for: block)
    form.text = "Raised the limit."
    desk.desk.app.change { $0.isAllowed = false }
    await desk.steps.confirm()
    #expect(form.error as? TasksAppError == .disconnected)
    desk.steps.close()
    #expect(desk.steps.open == nil)
    #expect(desk.steps.taken(on: block) == nil)

    // A note in between has a form of its own.
    #expect(try desk.open(.note, for: block).text.isEmpty)
    let again = try desk.open(.finish, for: block)
    #expect(again.text == "Raised the limit.")
    #expect(again.error as? TasksAppError == .disconnected)
    desk.desk.app.change { $0.isAllowed = true }
    await desk.steps.confirm()
    #expect(desk.task.solution == "Raised the limit.")

    // Another task, and another block, start afresh.
    let next = try desk.start(TasksAppDesk.footer, at: 30)
    #expect(try desk.open(.finish, for: next).text.isEmpty)
}

@MainActor
@Test func `a text that is too long is cut where the Tasks app would cut it`() throws {
    let desk = try StepDesk()
    let form = try desk.open(.note, for: desk.start())
    form.text = String(repeating: "a", count: IssueNote.limit + 1)
    #expect(form.text.utf16.count == IssueNote.limit)
}

// MARK: - When it is offered

@MainActor
@Test func `after a block ended its task is offered until the next one starts`() throws {
    let desk = try StepDesk()
    #expect(try desk.engine.latestBlock() == nil)
    let block = try desk.start()
    #expect(try desk.engine.latestBlock() === block)
    try desk.engine.end(at: at(20))
    #expect(try desk.engine.latestBlock() === block)
    #expect(desk.steps.offers(for: block) == [.finish, .note])

    // One that runs out ends as well, long after.
    let next = try desk.start(TasksAppDesk.footer, at: 30)
    #expect(try desk.engine.latestBlock() === next)
    try desk.engine.settle(at: at(900))
    #expect(try desk.engine.latestBlock() === next)
    #expect(next.state == .done)
}

@MainActor
@Test func `what was read is forgotten, and the way back from a finished task is not`() async throws {
    let desk = try StepDesk()
    let block = try desk.start()
    let note = try desk.open(.note, for: block)
    note.text = "Waits for the new export."
    await desk.steps.confirm()
    desk.steps.panelOpened()
    #expect(desk.steps.taken(on: block) == nil)

    let finish = try desk.open(.finish, for: block)
    await desk.steps.confirm()
    desk.steps.panelOpened()
    #expect(desk.steps.taken(on: block) === finish)

    // Once another block runs, the line of this one is gone.
    #expect(try desk.steps.taken(on: desk.start(TasksAppDesk.footer, at: 30)) == nil)
}

@MainActor
@Test func `an issue of Jira or Trello, one with no tracker and none offer nothing`() throws {
    let desk = try StepDesk()
    #expect(try desk.steps.offers(for: desk.start(nil)).isEmpty)

    let web = desk.desk.desk.issues
    try desk.engine.start(web.desk.acme, project: web.webShop, issue: SampleData.issues[0], at: at(5))
    let block = try #require(try desk.engine.runningBlock())
    #expect(block.issueLink?.trackerAccount != nil)
    #expect(desk.steps.offers(for: block).isEmpty)
    desk.steps.open(.finish, for: block) { _ in .failure(IssueTrackerError.unreachable) }
    #expect(desk.steps.open == nil)

    try desk.engine.start(web.desk.acme, issue: DontBurnCore.Issue(trackerKind: nil, key: "T-5", title: ""), at: at(6))
    #expect(try desk.steps.offers(for: #require(try desk.engine.runningBlock())).isEmpty)
    for kind in TrackerKind.allCases where kind != .tasksApp {
        #expect(kind.capabilities.isDisjoint(with: [.finishIssue, .addNote]))
    }
}

@Test func `a tracker without the capability refuses each of the steps`() async {
    let jira = SampleIssueTracker()
    let note = IssueNote(text: "Waits.", isProblem: false)
    await #expect(throws: IssueTrackerError.unsupported(.finishIssue)) {
        try await jira.finishIssue("ACM-412", solution: "", insteadOf: [])
    }
    await #expect(throws: IssueTrackerError.unsupported(.finishIssue)) { try await jira.reopenIssue("ACM-412") }
    await #expect(throws: IssueTrackerError.unsupported(.addNote)) { try await jira.addNote(note, to: "ACM-412") }
    await #expect(throws: IssueTrackerError.unsupported(.addNote)) { try await jira.holdsNote(note, on: "ACM-412") }
}

// MARK: - In the picker of the running block

@MainActor
@Test func `the picker offers the steps on the current task, after opening it and before taking it off`() {
    let task = DontBurnCore.Issue(
        trackerKind: .tasksApp, key: "T-5", title: "Nightly import fails", webAddress: TasksApp.address(ofTask: "T-5"),
    )
    let picker = IssuePicker(
        title: "Data platform", current: task, earlier: [], tracker: nil, clock: SkippingClock(),
        steps: [.finish, .note],
    )
    #expect(picker.lines == ["#current", "open T-5", "finish T-5", "note on T-5", "take T-5 off"])
    // Return still opens it.
    #expect(picker.selectedRow == picker.rows[1])
    #expect(picker.press(.downArrow, isComposing: false) == .used)
    #expect(picker.press(.returnKey(), isComposing: false) == .take(.step(.finish, key: "T-5")))

    picker.text = "import"
    #expect(!picker.rows.contains(.step(.finish, key: "T-5")))
}

// MARK: - The form's keys

@MainActor
@Test func `on the form Return adds a line, with command it confirms once, and Escape goes back`() throws {
    let desk = try StepDesk()
    let form = try desk.open(.finish, for: desk.start())

    #expect(form.press(.returnKey(), isComposing: false) == .passOn)
    #expect(form.press(.returnKey(.command), isComposing: false) == .confirm)
    #expect(form.press(.returnKey(.command, keypad: true), isComposing: false) == .confirm)
    #expect(form.press(.returnKey(.command).held, isComposing: false) == .used)
    #expect(form.press(.escape(), isComposing: false) == .goBack)
    for text in ["p", "b", "s", "e", "+", "1"] {
        #expect(form.press(.typed(text), isComposing: false) == .passOn)
        #expect(form.press(.typed(text, .command), isComposing: false) == .keepsMeaning)
    }
    for key in [PressedKey.returnKey(.command), .escape(), .typed("p")] {
        #expect(form.press(key, isComposing: true) == .passOn)
    }
}

// MARK: - The sample

@Test func `the sample Tasks app finishes a task, puts it back and keeps its last note`() async throws {
    let tracker = SampleData.tracker(for: .tasksApp)
    let first = try #require(try await tracker.myIssues().first)
    let mark = try #require(try await tracker.openIssues(since: nil)).mark

    try await tracker.finishIssue(first.key, solution: "Raised the limit.", insteadOf: [])
    #expect(try await !tracker.myIssues().contains(first))
    #expect(try #require(try await tracker.openIssues(since: mark)).entries.allSatisfy { $0.issue != first })
    #expect(try await tracker.issue(for: first.key) == first)
    try await tracker.reopenIssue(first.key)
    #expect(try await tracker.openIssues(since: mark) == nil)

    let note = IssueNote(text: "Waits.", isProblem: false)
    try await tracker.addNote(note, to: first.key)
    #expect(try await tracker.holdsNote(note, on: first.key))
    #expect(try await !tracker.holdsNote(IssueNote(text: "Waits.", isProblem: true), on: first.key))
    await #expect(throws: IssueTrackerError.notFound) { try await tracker.addNote(note, to: "T-999") }
}
