@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #275: where writing by itself ends. Nothing goes where others read it,
// nothing goes twice, what stays with the owner says so, and one row that
// can't go holds up no other. Nine is ten o'clock in Prague, on 15 Jan.

// MARK: - Never where others read it

@MainActor
@Test func `a try that failed before the project moved to Jira never goes there without his click`() async throws {
    let desk = try TasksAppDesk()
    let jira = WorklogTracker()
    // On the Tasks app by mistake, where no task has a ticket's key.
    let entry = try desk.entry(0, 30, on: DontBurnCore.Issue(trackerKind: nil, key: "ACM-412", title: ""))
    try await desk.write()
    #expect(try desk.row("ACM-412", since: nineDay).worklogState == .failed(.unknownIssue))

    desk.project.useTracker(desk.desk.issues.jira)
    try entry.link(fitting: issue412)
    try desk.context.save()
    try await desk.sender(jira: jira).write([nineDay], since: nineDay, calendar: prague) { at(600) }

    #expect(jira.calls.isEmpty)
    #expect(try !desk.row("ACM-412", since: nineDay).goesByItself)
    #expect(try desk.row("ACM-412", since: nineDay).waitsForHim)
}

@MainActor
@Test func `an add whose answer was lost before the project moved never turns into one for Jira`() async throws {
    let desk = try TasksAppDesk()
    let jira = WorklogTracker()
    let entry = try desk.entry(0, 30)
    desk.app.loseAnswer(to: "logTime")
    try await desk.write()
    // It is not there after all, and Jira happens to have an issue of that key.
    desk.app.change { $0.tasks[4].time = [] }
    desk.project.useTracker(desk.desk.issues.jira)
    try entry.link(fitting: DontBurnCore.Issue(trackerKind: .jira, key: "T-5", title: ""))
    try desk.context.save()

    try await desk.sender(jira: jira).write([nineDay], since: nineDay, calendar: prague) { at(600) }

    #expect(jira.calls.isEmpty)
    #expect(try desk.row("T-5", since: nineDay).waitsForHim)
}

@MainActor
@Test func `while it writes by itself, no tracker that others read is within its reach`() throws {
    let desk = try TasksAppDesk()
    let sender = desk.sender()
    sender.work = .writing
    #expect(throws: WorklogSenderError.needsHisClick) {
        try sender.tracker(for: desk.desk.issues.jira)
    }
    #expect(throws: Never.self) { try sender.tracker(for: desk.account) }
}

// MARK: - What he typed, and what is gone

@MainActor
@Test func `a number he typed goes with its time, and counts for none he tracks later`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try desk.row("T-5", since: nineDay).keep(wholeMinutes(20), in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 20 owner"])

    // Moved to another task, as from the day's list.
    try entry.link(fitting: TasksAppDesk.footer)
    try desk.context.save()
    #expect(try desk.row("T-5", since: nineDay).worklogState == .toRemove)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])

    try desk.entry(60, 105)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:00 45 owner"])
}

@MainActor
@Test func `a break that begins brings what came before it, and its own time once it ended`() async throws {
    let desk = try TasksAppDesk()
    desk.desk.issues.desk.globex.breaksCount = true
    try desk.entry(0, 25)
    let pause = try insert(desk.context, desk.desk.issues.desk.globex, at(25), nil, kind: .break, project: desk.project)
    try pause.link(fitting: TasksAppDesk.nightlyImport)
    try desk.context.save()

    try await desk.write(at: at(27))
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 25 owner"])
    // The page counts the break as it goes, and says that nothing waits for him.
    let row = try #require(try desk.review(now: at(27), since: nineDay).rows.first)
    #expect(row.toTracker == wholeMinutes(27))
    #expect(row.isLeftToApp)

    pause.end = at(30)
    try desk.context.save()
    try await desk.write(at: at(30))
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
}

// MARK: - What is there already

@MainActor
@Test(arguments: ["a changed", "a removed"])
func `a change whose answer was lost is taken as done, and not as his own change there`(what: String) async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    if what == "a changed" {
        entry.end = at(40)
    } else {
        desk.context.delete(entry)
    }
    try desk.context.save()
    desk.app.loseAnswer(to: "editTime")
    try await desk.write()
    #expect(try desk.row("T-5", since: nineDay).worklogState == .failed(.noAnswer))

    let calls = desk.app.operations.count
    try await desk.write()

    // One look, and nothing more to do.
    #expect(desk.app.operations.dropFirst(calls) == ["get"])
    #expect(desk.app.hours("T-5") == (what == "a changed" ? ["h1 2026-01-15 10:00 40 owner"] : []))
    #expect(try desk.review(since: nineDay).rows.allSatisfy { $0.worklogState == .sent })
    #expect(try desk.context.fetchCount(FetchDescriptor<WorklogPush>()) == (what == "a changed" ? 1 : 0))
}

// MARK: - What stays with him

@MainActor
@Test func `what a day of weeks ago still owes waits for his click, and says so`() async throws {
    let desk = try TasksAppDesk()
    let (now, since) = (at(20 * 1440), prague.startOfDay(for: at(-1440)))
    try desk.entry(0, 30)
    // Nothing was written for three weeks, as while the Tasks app was not on the Mac.
    try await desk.write(since: since, at: now)
    #expect(desk.app.hours("T-5").isEmpty)

    let review = try desk.review(now: now, since: since)
    #expect(review.rows.map(\.waitsForHim) == [true])
    #expect(review.dayLine == .toSend(wholeMinutes(30)))
    let steps = try await desk.sender().prepare(review)
    #expect(steps.map(\.action) == [.add])

    // A change of that day brings it by itself, however long ago it was.
    try await desk.write(since: since, changed: [nineDay], at: now)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.review(now: now, since: since).rows.map(\.waitsForHim) == [false])
}

@MainActor
@Test(arguments: ["Europe/Lisbon", "Asia/Tokyo", "Pacific/Auckland", "Pacific/Honolulu", "Pacific/Kiritimati"])
func `time written in one time zone is written again in no other, however far`(zone: String) async throws {
    let desk = try TasksAppDesk()
    let since = prague.startOfDay(for: at(-3 * 1440))
    // One stretch in the morning and one late in the evening.
    try desk.entry(-60, -30)
    try desk.entry(800, 830)
    try await desk.write(since: since, at: at(840))
    let there = desk.app.hours("T-5")
    #expect(there.count == 1)

    var calendar = prague
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    let sender = desk.sender()
    let days = TimeReview.daysToWrite(since: since, changed: [], now: at(1300), calendar: calendar)
    try await sender.write(days, since: since, calendar: calendar) { at(1300) }
    #expect(desk.app.hours("T-5") == there)

    // Two days later it goes by itself again.
    try desk.entry(3 * 1440, 3 * 1440 + 20)
    let later = TimeReview.daysToWrite(since: since, changed: [], now: at(3 * 1440 + 30), calendar: calendar)
    try await sender.write(later, since: since, calendar: calendar) { at(3 * 1440 + 30) }
    #expect(desk.app.hours("T-5").count == there.count + 1)
}

// MARK: - One row and the others

@MainActor
@Test(arguments: [TasksAppError.broken as any Error & Sendable, IssueTrackerError.unexpectedResponse])
func `a task whose file can't be read holds up no other`(error: any Error & Sendable) async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30, on: TasksAppDesk.footer)
    try desk.entry(30, 60)
    desk.app.fail("get", with: error)

    try await desk.write()

    #expect(try desk.row("T-1", since: nineDay).waitsForHim)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:30 30 owner"])
}

/// His click on Send while the sender writes by itself.
@MainActor
private final class Click {
    var sender: WorklogSender?
    private(set) var sending: Task<Void, any Error>?

    func send(_ steps: [WorklogStep]) {
        sending = Task { [sender] in try await sender?.send(steps) { sentTime } }
    }
}

@MainActor
@Test func `his Send waits for the one worklog that is on its way, goes first, and the rest stays due`() async throws {
    let desk = try TasksAppDesk()
    let jira = WorklogTracker()
    try desk.entry(0, 30, on: TasksAppDesk.footer)
    try desk.entry(30, 60)
    try desk.desk.entry(60, 120, on: issue412)
    let steps = try await desk.sender(jira: jira).prepare(desk.review(since: nineDay))
    #expect(steps.map(\.issueKey) == ["ACM-412"])

    let click = Click()
    let program = InterruptedTasksApp(desk.app, before: "logTime") { click.send(steps) }
    let sender = WorklogSender(context: desk.context, timeZone: prague.timeZone) { account in
        guard account.kind == .tasksApp else { return jira }
        return try TasksAppTracker(address: account.baseAddress, project: nil, program: program)
    }
    click.sender = sender
    var freed = 0
    sender.onFree = { freed += 1 }
    await #expect(throws: WorklogSenderError.busy) {
        try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    }
    try await click.sending?.value

    #expect(jira.calls("add") == ["add ACM-412 3600"])
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(desk.app.hours("T-5").isEmpty)
    // Told once, when his own is done, which is the moment for the rest.
    #expect(freed == 1)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:30 30 owner"])
}
