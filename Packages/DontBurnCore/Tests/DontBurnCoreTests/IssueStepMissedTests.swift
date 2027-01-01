@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #278: a step the Tasks app did not take is never lost without a word,
// also when he left its form before the answer came, and no text is there twice.

private extension StepDesk {
    /// Opens the form of `kind` for `block`, confirms it with `text`, and
    /// `leaves` just before the app there fails.
    func fail(
        _ kind: IssueStep.Kind, _ text: String, for block: TimeBlock,
        leaves: @escaping @MainActor @Sendable () -> Void,
    ) async throws -> IssueStep {
        let operation = kind == .finish ? "update" : "comment"
        let program = InterruptedTasksApp(desk.app, before: operation, meanwhile: leaves)
        steps.open(kind, for: block) { _ in
            Result { try TasksAppTracker(address: acmeTasksAddress, project: nil, program: program) }
        }
        let form = try #require(steps.open)
        form.text = text
        desk.app.fail(operation)
        await steps.confirm()
        return form
    }
}

@MainActor
@Test func `a step that fails after he left its form is told, whatever block runs by then`() async throws {
    let desk = try StepDesk()
    let steps = desk.steps
    let block = try desk.start()
    let finish = try await desk.fail(.finish, "Raised the limit.", for: block) { steps.close() }
    let note = try await desk.fail(.note, "Ask on Monday.", for: block) { steps.close() }

    // The next block is on another task, so no form is offered for this one.
    #expect(try steps.offers(for: desk.start(TasksAppDesk.footer, at: 30)) == [.finish, .note])
    steps.panelOpened()
    #expect(steps.missed.map(\.kind) == [.finish, .note])
    #expect(finish.error as? IssueTrackerError == .unreachable)

    steps.open(missed: finish)
    #expect(steps.open === finish)
    #expect(finish.text == "Raised the limit.")
    await steps.confirm()
    #expect(desk.task.status == "done")
    #expect(desk.task.solution == "Raised the limit.")
    #expect(steps.missed.map(\.kind) == [.note])

    steps.open(missed: note)
    await steps.confirm()
    #expect(desk.task.comments.map(\.text) == ["Ask on Monday."])
    #expect(steps.missed.isEmpty)
    // One that is over opens no more.
    steps.open(missed: note)
    #expect(steps.open == nil)
}

@MainActor
@Test func `one whose failure he saw is told until the panel opens again, and one left open until he reads it`(
) async throws {
    let desk = try StepDesk()
    let steps = desk.steps
    let block = try desk.start()
    let form = try await desk.fail(.finish, "", for: block) {}
    #expect(steps.open === form)
    #expect(steps.missed.map(\.kind) == [.finish])

    // The panel closed on the form, maybe before the answer came.
    steps.panelOpened()
    #expect(steps.open == nil)
    #expect(steps.missed.map(\.kind) == [.finish])
    steps.panelOpened()
    #expect(steps.missed.map(\.kind) == [.finish])

    steps.open(missed: form)
    steps.close()
    #expect(steps.missed.map(\.kind) == [.finish])
    steps.panelOpened()
    #expect(steps.missed.isEmpty)
    // For the same task it still waits as he left it.
    #expect(try desk.open(.finish, for: block) === form)
}

@MainActor
@Test(arguments: IssueStep.Kind.allCases)
func `a text with blanks at the ends of its lines is there once, also after a lost answer`(
    kind: IssueStep.Kind,
) async throws {
    let desk = try StepDesk()
    let form = try desk.open(kind, for: desk.start())
    form.text = "Raised the limit.  \r\n\t\n- checked\u{7} on Monday \t\n"
    desk.desk.app.loseAnswer(to: kind == .finish ? "update" : "comment")
    await desk.steps.confirm()
    #expect(form.error as? IssueTrackerError == .noAnswer)
    await desk.steps.confirm()

    #expect(form.isOver)
    let there = kind == .finish ? [desk.task.solution] : desk.task.comments.map(\.text)
    #expect(there == ["Raised the limit.\n\n- checked on Monday"])
}

/// What he typed first and then: with more at the end, and with less at the start.
private let changedTexts = [
    ("Checked on Monday", "Checked on Monday and on Tuesday."),
    ("Checked on Monday.", "on Monday."),
    ("Checked on Monday.\n\nAsk on Tuesday.", "Ask on Tuesday."),
]

@MainActor
@Test(arguments: changedTexts, [false, true])
func `a solution he changes after a lost answer takes the place of the one that got there`(
    texts: (first: String, last: String), isMade: Bool,
) async throws {
    let desk = try StepDesk()
    let app = desk.desk.app
    app.change { $0.tasks[4].solution = "Raised the limit." }
    let form = try desk.open(.finish, for: desk.start())
    form.text = texts.first
    if isMade {
        app.loseAnswer(to: "update")
    } else {
        app.fail("update", with: IssueTrackerError.noAnswer)
    }
    await desk.steps.confirm()
    form.text = "Not this one"
    app.fail("update", with: IssueTrackerError.noAnswer)
    await desk.steps.confirm()
    form.text = texts.last
    await desk.steps.confirm()
    #expect(form.isOver)
    #expect(desk.task.solution == "Raised the limit.\n\n\(texts.last)")
}

@MainActor
@Test func `a note he changes after a lost answer goes beside the one there only when he says so`() async throws {
    let desk = try StepDesk()
    let form = try desk.open(.note, for: desk.start())
    form.text = "Ask on Monday"
    desk.desk.app.loseAnswer(to: "comment")
    await desk.steps.confirm()
    form.text = "Ask on Tuesday."
    await desk.steps.confirm()
    #expect(form.error as? IssueStepError == .earlierIsThere)
    #expect(form.canConfirm)
    #expect(desk.task.comments.map(\.text) == ["Ask on Monday"])

    await desk.steps.confirm()
    #expect(form.isOver)
    #expect(desk.task.comments.map(\.text) == ["Ask on Monday", "Ask on Tuesday."])
}
