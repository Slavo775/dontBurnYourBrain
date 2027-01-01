@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #275: a change that went out and whose answer was lost. The app knows
// what it sent, so it never takes that for a change the owner made there by
// hand, and the next moment brings what is right by then.

private let dayBefore = nineDay.addingTimeInterval(-86400)

@MainActor
@Test(arguments: [false, true])
func `time that grew since a lost change goes on, whether or not that change got through`(isMade: Bool) async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    for end in [50.0, 60, 70] {
        entry.end = at(end)
        try desk.context.save()
        if isMade {
            desk.app.loseAnswer(to: "editTime")
        } else {
            desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
        }
        try await desk.write()
        #expect(try desk.row("T-5", since: nineDay).worklogState == .failed(.noAnswer))
        #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 \(isMade ? Int(end) : 30) owner"])
    }

    entry.end = at(80)
    try desk.context.save()
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 80 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)
}

@MainActor
@Test func `time that is as it was before a lost change is set right there`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    entry.end = at(50)
    try desk.context.save()
    desk.app.loseAnswer(to: "editTime")
    try await desk.write()

    entry.end = at(30)
    try desk.context.save()
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)

    // Nothing is left of it, so the next write asks nothing.
    let calls = desk.app.calls.count
    try await desk.write()
    #expect(desk.app.calls.count == calls)
}

@MainActor
@Test func `time that comes back after a lost removal is there again`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 30)
    try await desk.write()
    try desk.row("T-5", since: nineDay).keep(isLeftOut: true, in: desk.context)
    desk.app.loseAnswer(to: "editTime")
    try await desk.write()
    #expect(desk.app.hours("T-5").isEmpty)

    try desk.row("T-5", since: nineDay).keep(isLeftOut: false, in: desk.context)
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .sent)
}

@MainActor
@Test func `what he changed there after a lost change is his, and a refused one leaves nothing`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 30)
    try await desk.write()
    entry.end = at(50)
    try desk.context.save()
    desk.app.fail("editTime", with: TasksAppError.broken)
    try await desk.write()
    #expect(try desk.row("T-5", since: nineDay).sent.push?.triedSeconds == nil)

    desk.app.loseAnswer(to: "editTime")
    try await desk.write()
    desk.app.change { $0.tasks[4].time[0].minutes = 45 }
    entry.end = at(60)
    try desk.context.save()
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 45 owner"])
    #expect(try desk.row("T-5", since: nineDay).worklogState == .failed(.changedThere))

    // The sheet shows his numbers there beside those that go.
    let steps = try await desk.sender().prepare(desk.review(since: nineDay))
    #expect(steps.map(\.trackerHas?.seconds) == [45 * 60])
}

@MainActor
@Test(arguments: [false, true])
func `an entry that gets another project keeps its hours there by itself`(isRemovalLost: Bool) async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let entry = try desk.entry(0, 30)
    try await desk.write()
    try entry.assign(other)
    try desk.context.save()
    if isRemovalLost {
        desk.app.loseAnswer(to: "editTime")
        try await desk.write()
    }
    try await desk.write()

    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.review(since: nineDay).rows.map(\.project.id) == [other.id])
    #expect(try desk.review(since: nineDay).rows.map(\.worklogState) == [.sent])
}

@MainActor
@Test func `what he confirmed never takes away what was written by itself since`() async throws {
    let desk = try TasksAppDesk()
    let today = try desk.entry(0, 30)
    try await desk.write(since: dayBefore, changed: [dayBefore])
    // He moves it to the day before, and the app there is gone for a moment.
    desk.context.delete(today)
    try desk.entry(-1440, -1380)
    desk.app.fail("get", with: IssueTrackerError.unreachable)
    try await desk.write(since: dayBefore, changed: [dayBefore])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 30 owner"])

    // The sheet asks to remove today's, but before he answers, all of it goes by itself.
    let sender = desk.sender()
    let steps = try await sender.prepare(desk.review(since: dayBefore))
    #expect(steps.map(\.action) == [.remove])
    try await desk.write(since: dayBefore, changed: [dayBefore])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-14 10:00 60 owner"])
    try await sender.send(steps) { sentTime }
    #expect(desk.app.hours("T-5") == ["h1 2026-01-14 10:00 60 owner"])
}

@MainActor
@Test func `an entry with the number of a removed one is written once, and the removed one stays away`() async throws {
    let desk = try TasksAppDesk()
    let other = try desk.project(before: desk.project)
    let first = try desk.entry(0, 30)
    try await desk.write()
    desk.app.change { $0.tasks[4].time = [] }
    let second = try desk.entry(60, 90)
    try second.assign(other)
    try desk.context.save()
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:00 30 owner"])

    // Changed or gone here, the first one touches nothing there.
    first.end = at(40)
    try desk.context.save()
    try await desk.write()
    #expect(try desk.review(since: nineDay).rows.map(\.worklogState) == [.sent, .failed(.changedThere)])
    desk.context.delete(first)
    try desk.context.save()
    try await desk.write()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:00 30 owner"])
    #expect(try desk.review(since: nineDay).rows.map(\.worklogState) == [.sent])
}
