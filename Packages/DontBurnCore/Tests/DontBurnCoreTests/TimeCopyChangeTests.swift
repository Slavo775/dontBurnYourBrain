@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: what is also written to the Tasks app follows each change here,
// leaves alone what was changed there by hand, and is never there twice.

private let (checkout, release) = (SampleData.issues[0], SampleData.issues[2])

@MainActor
@Test func `an entry moved to another ticket leaves the first task and gets to the second`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: checkout)
    let entry = try desk.entry(30, 50, on: checkout)
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 50 owner"])

    try entry.link(fitting: release)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(desk.app.hours("T-7") == ["h1 2026-01-15 10:30 20 owner"])

    for entry in desk.webShop.entries ?? [] {
        desk.desk.context.delete(entry)
    }
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").isEmpty && desk.app.hours("T-7").isEmpty)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
}

@MainActor
@Test func `what was changed or removed there by hand is left as it is, and says so`() async throws {
    let desk = try CopyDesk()
    let first = try desk.entry(0, 30, on: checkout)
    let second = try desk.entry(60, 80, on: release)
    try await desk.desk.write()
    desk.app.change { state in
        state.tasks[5].time[0].minutes = 45
        state.tasks[6].time = []
    }
    (first.end, second.end) = (at(35), at(85))
    let third = try desk.entry(90, 100, on: nil)
    try desk.desk.context.save()
    try await desk.desk.write()

    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 45 owner"])
    #expect(desk.app.hours("T-7").isEmpty)
    #expect(desk.app.hours("T-8") == ["h1 2026-01-15 11:30 10 owner"])
    #expect(try desk.failure() == .changedThere)
    let left = try desk.desk.context.fetch(FetchDescriptor<TimeCopy>())
    #expect(left.filter(\.isChangedThere).count == 2)

    // Gone here too, the one that was removed there leaves nothing to say.
    desk.desk.context.delete(second)
    third.end = at(110)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-8") == ["h1 2026-01-15 11:30 20 owner"])
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 2)
}

@MainActor
@Test(arguments: [false, true])
func `an answer that was lost leaves no time there twice, also when the time grew since`(isMade: Bool) async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    if isMade {
        desk.app.loseAnswer(to: "logTime")
    } else {
        desk.app.fail("logTime", with: IssueTrackerError.noAnswer)
    }
    try await desk.desk.write()
    #expect(try desk.failure() == .noAnswer)

    entry.end = at(50)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 50 owner"])
    #expect(desk.app.change { $0.tasks.count } == 6)
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `an app that is gone ends it, and the next moment brings everything`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: checkout)
    try desk.entry(60, 80, on: release)
    desk.app.change { $0.isAllowed = false }
    try await desk.desk.write()
    #expect(desk.app.operations.isEmpty)
    #expect(try desk.failure() == .appDisconnected)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 1)

    desk.app.change { $0.isAllowed = true }
    try await desk.desk.write()
    #expect(desk.made().count == 2)
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `a task deleted there is found or made again by its ticket`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    desk.app.change { $0.tasks[5].id = "T-99" }
    try desk.entry(1440, 1470, on: checkout)
    try await desk.desk.write(at: at(2000))

    // The day before is left as it is, and today went to the one with the ticket.
    #expect(desk.app.hours("T-99").last == "h2 2026-01-16 10:00 30 owner")
    #expect(desk.app.change { $0.tasks.count } == 6)
}

@MainActor
@Test(arguments: [false, true])
func `a change whose answer was lost is not taken for his own there`(isMade: Bool) async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    for end in [40.0, 50, 60] {
        entry.end = at(end)
        try desk.desk.context.save()
        if isMade {
            desk.app.loseAnswer(to: "editTime")
        } else {
            desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
        }
        try await desk.desk.write()
        #expect(try desk.failure() == .noAnswer)
        #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 \(isMade ? Int(end) : 30) owner"])
    }
    // As it was before the last one, too.
    entry.end = at(50)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 50 owner"])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `time that comes back after a lost removal is there again, once`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    entry.end = at(0.5)
    try desk.desk.context.save()
    desk.app.loseAnswer(to: "editTime")
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").isEmpty)

    entry.end = at(45)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 45 owner"])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `why time could not go is forgotten with the time`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    desk.app.change { $0.isAllowed = false }
    try await desk.desk.write()
    #expect(try desk.failure() == .appDisconnected)

    desk.desk.context.delete(entry)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
    #expect(desk.app.operations.isEmpty)
}

@MainActor
@Test func `a note the app keeps without its key goes once, and again only when it changes`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout, note: "Tried token=abc123 first")
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner Tried … first"])
    let calls = desk.app.calls.count
    try await desk.desk.write()
    #expect(desk.app.calls.count == calls)

    entry.end = at(40)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 40 owner Tried … first"])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `a lost add is not forgotten when the next look fails, and a failure is once all is well`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    desk.app.loseAnswer(to: "logTime")
    try await desk.desk.write()
    // The app is gone before the add could go again.
    desk.app.fail("list", with: IssueTrackerError.unreachable)
    try await desk.desk.write()
    #expect(try desk.failure() == .unreachable)

    desk.desk.context.delete(entry)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").isEmpty)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)

    // Changed and changed back while it was gone: nothing is left to do, and nothing to say.
    let other = try desk.entry(60, 80, on: checkout)
    try await desk.desk.write()
    other.end = at(90)
    try desk.desk.context.save()
    desk.app.fail("get", with: IssueTrackerError.unreachable)
    try await desk.desk.write()
    #expect(try desk.failure() == .unreachable)
    other.end = at(80)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(try desk.failure() == nil)
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 11:00 20 owner"])
}
