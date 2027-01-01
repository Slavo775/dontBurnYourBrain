@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #275: while the owner's switch is on, his time on tasks of the Tasks
// app gets there without the sheet. Nine is ten o'clock in Prague, on 15 Jan.

@MainActor
@Test func `each stretch is there once it ended, and the day stays one entry`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])

    let running = try desk.entry(60, 61)
    running.end = nil
    try await desk.write(at: at(90))
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])

    running.end = at(95)
    try await desk.write(at: at(95))
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 65 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)

    // Nothing is left to do, so the next moment only looks at the store.
    let calls = desk.app.calls.count
    try await desk.write()
    #expect(desk.app.calls.count == calls)
}

@MainActor
@Test func `a number and a comment go as he typed them, and a row he left out is taken back`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30, note: "Read the log")
    try desk.row("T-5").keep(wholeMinutes(20), in: desk.context)
    try desk.row("T-5").keep(comment: "Half of it", in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 20 owner Half of it"])

    // His number holds against more time, as it does for a row he sends himself.
    try desk.entry(40, 60, note: "Tried again")
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 20 owner Half of it"])

    try desk.row("T-5").keep(isLeftOut: true, in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
    try desk.entry(70, 80)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
}

@MainActor
@Test func `the comment follows the notes until he writes his own, and stays once switched off`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])

    try desk.entry(40, 60, note: "Read the log")
    try await desk.write()
    let afternoon = try desk.entry(200, 230, note: "Skipped empty rows")
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 80 owner Read the log; Skipped empty rows"])

    // Off, a note that changes changes nothing there, and nothing waits.
    afternoon.note = "Skipped every empty row"
    #expect(try desk.row("T-5").comment == "Read the log; Skipped empty rows")
    #expect(try desk.row("T-5").worklogState == .sent)

    try desk.row("T-5", since: nineDay).keep(comment: "Import runs again", in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 80 owner Import runs again"])
}

@MainActor
@Test func `an entry he changed there is not written over, and his click decides`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    desk.app.change { $0.tasks[4].time[0].minutes = 25 }

    entry.end = at(40)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 25 owner"])
    let row = try desk.row("T-5", since: nineDay)
    #expect(row.worklogState == .failed(.changedThere))
    #expect(!row.isLeftToApp)

    let steps = try await desk.sender().prepare(desk.review(since: nineDay))
    #expect(steps.map(\.trackerHas?.seconds) == [25 * 60])
    try await desk.sender().send(steps) { sentTime }
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 40 owner"])

    // From then on it goes by itself again.
    entry.end = at(50)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 50 owner"])
}

@MainActor
@Test func `an entry he removed there does not come back by itself, and set right it goes on`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    let kept = try #require(desk.app.change { state in
        defer { state.tasks[4].time = [] }
        return state.tasks[4].time.first
    })

    entry.end = at(40)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
    #expect(try desk.row("T-5", since: nineDay).worklogState == .failed(.changedThere))

    desk.app.change { $0.tasks[4].time = [kept] }
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 40 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)
}

@MainActor
@Test func `days before the switch wait for his click, and so does everything for Jira`() async throws {
    let desk = try TasksAppDesk()
    let jira = WorklogTracker()
    let dayBefore = nine.addingTimeInterval(-24 * 60 * 60)
    try desk.entry(-24 * 60, -24 * 60 + 30)
    try desk.entry(0, 30)
    try desk.desk.entry(60, 120, on: issue412)

    let days = [nineDay, prague.startOfDay(for: dayBefore)]
    try await desk.sender(jira: jira).write(days, since: nineDay, calendar: prague) { at(600) }

    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(jira.calls.isEmpty)
    #expect(try desk.row("T-5", day: dayBefore, since: nineDay).worklogState == .toSend)
    #expect(try !desk.row("T-5", day: dayBefore, since: nineDay).goesByItself)
    #expect(try !desk.row("ACM-412", since: nineDay).goesByItself)
    #expect(try desk.row("ACM-412", since: nineDay).worklogState == .toSend)
}

@MainActor
@Test func `an entry moved to another task or deleted is right on both, however it was moved`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try desk.entry(40, 60)
    try await desk.write()

    var draft = EntryDraft(entry, now: at(600))
    draft.issue = TasksAppDesk.footer
    try EntryEditor(context: desk.context).update(entry, to: draft, at: at(600))
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 20 owner"])
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])

    // In Time review too, where a row that waits for his click is held back.
    #expect(throws: TimeReviewError.inTracker) {
        try desk.row("T-1").relink(to: TasksAppDesk.nightlyImport, in: desk.context, at: at(600))
    }
    try desk.row("T-1", since: nineDay).relink(to: TasksAppDesk.nightlyImport, in: desk.context, at: at(600))
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 50 owner"])
    #expect(desk.app.hours("T-1").isEmpty)

    for entry in try desk.context.fetch(FetchDescriptor<TimeEntry>()) {
        try EntryEditor(context: desk.context).delete(entry, at: at(600))
    }
    #expect(try desk.row("T-5", since: nineDay).worklogState == .toRemove)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)
    #expect(try desk.review(since: nineDay).rows.isEmpty)
}

@MainActor
@Test func `time across midnight is on both days`() async throws {
    let desk = try TasksAppDesk()
    // From 23:30 to 0:45 the next day.
    try desk.entry(810, 885)

    try await desk.write(at: at(900))

    #expect(desk.app.hours("T-5") == ["h1 2026-01-16 00:00 45 owner", "h2 2026-01-15 23:30 30 owner"])
}

@MainActor
@Test func `agents' time he accepted goes as theirs, and clearing it takes theirs away`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(30, 60)
    try desk.accept(75, from: 10)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:30 30 owner", "h2 2026-01-15 10:10 75 agent"])

    try desk.row("T-5", since: nineDay).clearProposed(in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:30 30 owner"])
}

@MainActor
@Test func `cleared time alone leaves no number of his behind, so what he tracks later goes`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(75)
    try await desk.write()
    try desk.row("T-5", since: nineDay).clearProposed(in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)

    try desk.entry(100, 130)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:40 30 owner"])
}

@MainActor
@Test func `without the app nothing is lost, one row says why, and the next moment catches up`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try desk.entry(40, 60, on: TasksAppDesk.footer)
    desk.app.change { $0.isAllowed = false }

    try await desk.write()
    // Rows are listed by key, so T-1 was tried, and T-5 would only have failed after it.
    #expect(try desk.row("T-1", since: nineDay).worklogState == .failed(.appDisconnected))
    #expect(try desk.row("T-5", since: nineDay).isLeftToApp)
    #expect(try waiting(desk) == 1)

    desk.app.change { $0.isAllowed = true }
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:40 20 owner"])
    #expect(try waiting(desk) == 0)
}

@MainActor
@Test func `an answer that was lost is looked for first, and a task that is gone holds up no other`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try desk.entry(40, 60, on: DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-0", title: "Gone"))
    desk.app.loseAnswer(to: "logTime")

    try await desk.write()
    #expect(try desk.row("T-0", since: nineDay).worklogState == .failed(.unknownIssue))
    #expect(try desk.row("T-5", since: nineDay).worklogState == .failed(.noAnswer))

    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)
}

/// How many of the day's rows wait for him while his switch is on.
@MainActor
private func waiting(_ desk: TasksAppDesk) throws -> Int {
    try TimeReview.waitingCount(in: desk.context, now: at(600), calendar: prague, writesSince: nineDay) {
        $0.kind.capabilities.contains(.keepTime)
    }
}

@MainActor
@Test func `only what waits for him is counted, named on the day and listed on the sheet`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    #expect(try waiting(desk) == 0)
    #expect(try desk.review(since: nineDay).dayLine == .open)
    #expect(try desk.review().dayLine == .toSend(wholeMinutes(30)))
    #expect(try await desk.sender().prepare(desk.review(since: nineDay)).isEmpty)

    try desk.desk.entry(60, 120, on: issue412)
    #expect(try waiting(desk) == 1)
    #expect(try desk.review(since: nineDay).dayLine == .toSend(wholeMinutes(60)))
    let steps = try await desk.sender().prepare(desk.review(since: nineDay))
    #expect(steps.map(\.issueKey) == ["ACM-412"])

    try await desk.write()
    #expect(try desk.review(since: nineDay).narrowed(to: desk.row("T-5").id).dayLine == .logged)
}

@MainActor
@Test func `it waits while the sheet asks or a send runs, and tells when it could go on`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    let sender = desk.sender()
    var freed = 0
    sender.onFree = { freed += 1 }

    sender.isAsking = true
    await #expect(throws: WorklogSenderError.busy) {
        try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    }
    #expect(freed == 0)
    sender.isAsking = false
    #expect(freed == 1)

    try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    #expect(freed == 2)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
}

@MainActor
@Test func `after the Mac's time zone changed, a day that was written before is not written twice`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try await desk.write()
    var lisbon = prague
    lisbon.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
    let sender = desk.sender()

    try desk.entry(1440, 1470)
    let days = TimeReview.daysToWrite(since: nineDay, changed: [], now: at(1500), calendar: lisbon)
    try await sender.write(days, since: nineDay, calendar: lisbon) { at(1500) }

    #expect(days.count == 2)
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner", "h2 2026-01-16 10:00 30 owner"])
}
