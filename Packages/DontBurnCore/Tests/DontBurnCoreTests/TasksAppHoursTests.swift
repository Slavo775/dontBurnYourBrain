@testable import DontBurnCore
import Foundation
import Testing

// Card #273: the owner's hours on tasks of the Tasks app, sent from the time
// review as worklogs are to Jira. Nine is ten o'clock in Prague, on 15 Jan.

@MainActor
@Test func `a day's time on a task is one entry there, from the first stretch, on the Mac's clock`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(60, 77, note: "Skipped empty rows")
    try desk.entry(0, 30, note: "Read the log")

    let steps = try await desk.sendDay()

    #expect(steps.map(\.trackerKind) == [.tasksApp])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 47 owner Read the log; Skipped empty rows"])
    #expect(try desk.row("T-5").worklogState == .sent)
}

@MainActor
@Test func `only a tracker that takes rounded time gets the workspace's step`() throws {
    let desk = try TasksAppDesk()
    desk.desk.issues.desk.globex.roundingStepMinutes = 30
    try desk.entry(0, 47)
    try desk.desk.entry(60, 107, on: issue412)

    #expect(try desk.row("T-5").toTracker == wholeMinutes(47))
    #expect(try desk.row("ACM-412").toTracker == wholeMinutes(45))
    // − and + still move by the workspace's step.
    #expect(try desk.row("T-5").stepped(1) == wholeMinutes(77))
}

@MainActor
@Test func `a changed row changes its entry, and a row left out takes it away`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try await desk.sendDay()

    try desk.row("T-5").keep(wholeMinutes(20), in: desk.context)
    try desk.row("T-5").keep(comment: "Half of it", in: desk.context)
    let change = try await desk.sendDay()
    #expect(change.map(\.action) == [.update])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 20 owner Half of it"])

    try desk.row("T-5").keep(isLeftOut: true, in: desk.context)
    let removal = try await desk.sendDay()
    #expect(removal.map(\.action) == [.remove])
    #expect(desk.app.hours("T-5").isEmpty)
    let rest = try await desk.sendDay()
    #expect(rest.isEmpty)
}

@MainActor
@Test func `an add whose answer was lost is found by the next send, and there is one entry`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    desk.app.loseAnswer(to: "logTime")

    try await desk.sendDay()
    #expect(try desk.row("T-5").worklogState == .failed(.noAnswer))
    let steps = try await desk.sendDay()

    #expect(steps.isEmpty)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.row("T-5").worklogState == .sent)
}

@MainActor
@Test func `a read that failed before the add proves that nothing went out`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    let steps = try await desk.sender().prepare(desk.review())
    desk.app.fail("hello", with: IssueTrackerError.noAnswer)

    try await desk.sender().send(steps) { sentTime }

    #expect(desk.app.hours("T-5").isEmpty)
    #expect(try desk.row("T-5").worklogState == .failed(.unreachable))
}

@MainActor
@Test func `an entry changed there by hand shows its numbers beside his, and one removed is not sent`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30, note: "Read the log")
    try await desk.sendDay()
    desk.app.change { $0.tasks[4].time[0].minutes = 90 }
    try desk.row("T-5").keep(wholeMinutes(40), in: desk.context)

    let steps = try await desk.sender().prepare(desk.review())
    #expect(steps.first?.trackerHas == Worklog(id: "h1@2026-01-15", seconds: 90 * 60, comment: "Read the log"))
    #expect(steps.first?.seconds == 40 * 60)

    desk.app.change { $0.tasks[4].time = [] }
    let again = try await desk.sendDay()
    #expect(again.map(\.action) == [.add])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 40 owner Read the log"])
}

@MainActor
@Test func `an entry that took the number of a removed one is never taken for it`() async throws {
    let desk = try TasksAppDesk()
    let yesterday = try desk.entry(-1440, -1425)
    try await desk.sendDay(at(-1440))
    // He takes it away there, and today's stretch, as long as it was, gets its number.
    desk.app.change { $0.tasks[4].time = [] }
    try desk.entry(0, 15)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 15 owner"])

    desk.context.delete(yesterday)
    try desk.context.save()
    try desk.review(day: at(-1440)).rows.first?.keep(isLeftOut: true, in: desk.context)
    let steps = try await desk.sendDay(at(-1440))
    #expect(steps.isEmpty)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 15 owner"])
    #expect(try desk.row("T-5").worklogState == .sent)
}

@MainActor
@Test(arguments: [false, true])
func `an entry that gets another project keeps its hours there`(isRemovalLost: Bool) async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let entry = try desk.entry(0, 30)
    try await desk.sendDay()
    try entry.assign(other)
    try desk.context.save()

    // The new row comes first, and the task keeps the same stretch only once.
    #expect(try desk.review().rows.map(\.project.id) == [other.id, desk.project.id])
    try desk.review().rows[1].keep(isLeftOut: true, in: desk.context)
    if isRemovalLost {
        desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
    }
    let steps = try await desk.sendDay()
    #expect(steps.map(\.action) == [.add, .remove])
    if isRemovalLost {
        #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner", "h2 2026-01-15 10:01 30 owner"])
        try await desk.sendDay()
        #expect(desk.app.hours("T-5") == ["h2 2026-01-15 10:01 30 owner"])
    } else {
        #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    }
    let rest = try await desk.sendDay()
    #expect(rest.isEmpty)
    #expect(try desk.review().rows.map(\.worklogState) == [.sent])
}

@MainActor
@Test func `a lost add never takes another row's entry for its own`() async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let entry = try desk.entry(0, 30)
    try await desk.sendDay()
    try entry.assign(other)
    try desk.review().rows[1].keep(isLeftOut: true, in: desk.context)
    // Neither the removal nor the add after it gets through.
    desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
    desk.app.fail("logTime", with: IssueTrackerError.noAnswer)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])

    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.review().rows.map(\.worklogState) == [.sent])
}

@MainActor
@Test func `an entry a minute later whose answer was lost is found again, and is there once`() async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let entry = try desk.entry(0, 30)
    try await desk.sendDay()
    try entry.assign(other)
    try desk.context.save()
    // The old row still has its entry there, so the new one goes a minute later, and that answer is lost.
    let tracker = LosingTasksApp(desk.app, call: 2, of: "logTime")
    let sender = desk.sender(through: tracker)
    try await sender.send(sender.prepare(desk.review())) { sentTime }
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner", "h2 2026-01-15 10:01 30 owner"])

    try desk.review().rows[1].keep(isLeftOut: true, in: desk.context)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h2 2026-01-15 10:01 30 owner"])
    #expect(try desk.review().rows.map(\.worklogState) == [.sent])
}

@MainActor
@Test(arguments: [false, true])
func `an entry that gets the number of one he removed there is not taken for that one`(
    isAnswerLost: Bool,
) async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let first = try desk.entry(0, 30)
    try await desk.sendDay()
    desk.app.change { $0.tasks[4].time = [] }
    let second = try desk.entry(60, 90)
    try second.assign(other)
    try desk.context.save()
    if isAnswerLost {
        desk.app.loseAnswer(to: "logTime")
        try await desk.sendDay()
    }
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:00 30 owner"])

    // What he takes away here is the one that is gone, not the one with its number.
    desk.context.delete(first)
    try desk.context.save()
    try desk.review().rows[1].keep(isLeftOut: true, in: desk.context)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:00 30 owner"])
    #expect(try desk.review().rows.map(\.worklogState) == [.sent])
}

@MainActor
@Test func `what was sent keeps its rounding when the project takes another tracker`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 47)
    try await desk.sendDay()
    let jira = desk.desk.issues.jira
    desk.project.useTracker(jira)
    try desk.context.save()

    #expect(try desk.row("T-5").toTracker == wholeMinutes(47))
    #expect(try desk.row("T-5").worklogState == .sent)

    // A try that failed is nowhere, so its row is the new tracker's.
    try desk.entry(60, 67, on: issue412)
    let push = try WorklogPush(
        day: desk.review().day, projectID: desk.project.id, issueKey: issue412.key, trackerAccountID: desk.account.id,
    )
    push.failure = .unknownIssue
    desk.context.insert(push)
    #expect(try desk.row(issue412.key).toTracker == wholeMinutes(0))
}

@MainActor
@Test func `time on a task that is gone there, or on a key that is no task's, is not sent`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try desk.entry(30, 60, on: DontBurnCore.Issue(trackerKind: nil, key: "ACM-412", title: ""))
    desk.app.change { $0.tasks.removeAll { $0.id == "T-5" } }

    let steps = try await desk.sendDay()

    #expect(steps.isEmpty)
    #expect(try stateLines(desk.review()) == [
        "ACM-412 failed(unknownIssue) add", "T-5 failed(unknownIssue) add",
    ])
    #expect(!desk.app.operations.contains("logTime"))
}

@MainActor
@Test func `an entry that began the day before starts at midnight on each of its days`() async throws {
    let desk = try TasksAppDesk()
    // Midnight in Prague is 600 minutes before nine: ten the evening before, to one in the night.
    try desk.entry(-720, -540)

    try await desk.sendDay()
    try await desk.sendDay(at(-720))

    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 00:00 60 owner", "h2 2026-01-14 22:00 120 owner"])
}

// MARK: - The comment

@Test(arguments: [
    ("Fixed the grid", "Fixed the grid"), ("  two\n\n lines\t here ", "two lines here"), ("\n", ""),
    ("bell\u{7} and \u{202E}marks\u{FEFF}", "bell and marks"), ("a\u{A0}b\u{2028}c", "a b c"),
])
func `a comment for the Tasks app is one line`(typed: String, kept: String) {
    #expect(TasksApp.note(typed) == kept)
    #expect(TrackerKind.tasksApp.worklogComment(typed) == kept)
    #expect(TrackerKind.jira.worklogComment(typed) == typed)
}

@Test func `a comment for the Tasks app has at most 2,000 characters, and a cut never halves one`() {
    #expect(TasksApp.note(String(repeating: "a", count: 2001)).utf16.count == 2000)
    #expect(TasksApp.note(String(repeating: "a", count: 1999) + "👍").utf16.count == 1999)
    #expect(TasksApp.note(String(repeating: "a", count: 1999) + " b") == String(repeating: "a", count: 1999))
}

@MainActor
@Test func `the sheet shows the comment as it is kept there, and typing is cut to what fits`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try desk.row("T-5").keep(comment: "Two \n lines ", in: desk.context)

    // The field keeps what he types, a space at its end too, or he could not go on.
    #expect(try desk.row("T-5").comment == "Two \n lines ")
    let steps = try await desk.sendDay()
    #expect(steps.map(\.comment) == ["Two lines"])
    #expect(try desk.row("T-5").worklogState == .sent)

    try desk.row("T-5").keep(comment: String(repeating: "a", count: 3000), in: desk.context)
    #expect(try desk.row("T-5").comment.count == 2000)
}

// MARK: - What goes wrong

@MainActor
@Test(arguments: [
    (TasksAppError.notInstalled, WorklogFailure.appMissing), (.tooOld, .appTooOld), (.needsNode, .appNeedsNode),
    (.disconnected, .appDisconnected), (.otherTasks, .appHasOtherTasks), (.broken, .appIsBroken),
])
func `each reason the app can't be used stays on the row, and nothing went out`(
    error: TasksAppError, failure: WorklogFailure,
) async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    let steps = try await desk.sender().prepare(desk.review())
    desk.app.fail("hello", with: error)

    try await desk.sender().send(steps) { sentTime }

    #expect(try desk.row("T-5").worklogState == .failed(failure))
    #expect(try desk.row("T-5").pendingAction == .add)
    #expect(desk.app.hours("T-5").isEmpty)
    // Its raw value is stored, so it reads back.
    #expect(WorklogFailure(rawValue: failure.rawValue) == failure)
}

@MainActor
@Test func `an answer without the entry is refused, and the next send looks for it`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    let steps = try await desk.sender().prepare(desk.review())
    let odd = ScriptedTasksApp.afterHello { _, id in #"{"id":\#(id),"ok":true,"result":{"entry":null}}"# }
    let sender = WorklogSender(context: desk.context, timeZone: prague.timeZone) { account in
        try TasksAppTracker(address: account.baseAddress, project: nil, program: odd)
    }

    try await sender.send(steps) { sentTime }

    #expect(odd.calls == ["hello", "logTime"])
    #expect(try desk.row("T-5").worklogState == .failed(.unexpectedResponse))
}
