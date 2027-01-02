@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Cards #280 and #281: what was copied of a project's time without a task,
// once the project's own tracker is the Tasks app. Each minute worked is there
// at most once: on its task, or in the copy, which only shrinks.

/// The task that takes the time without a task, the first one made.
private let restTask = "T-6"

@MainActor
private extension CopyDesk {
    /// The project works with the Tasks app itself from now on.
    func close() throws {
        webShop.useTracker(desk.account)
        webShop.trackerScope = "acme-web"
        try desk.context.save()
    }

    /// Gives `entry` the task T-1, or takes it away for `nil`.
    func give(_ entry: TimeEntry, _ task: DontBurnCore.Issue?) throws {
        try entry.link(fitting: task)
        try desk.context.save()
    }

    /// Minutes in the copy and on T-1, as the Tasks app has them.
    func minutes() -> [Int] {
        app.change { state in
            [restTask, "T-1"].map { id in
                (state.tasks.first { $0.id == id }?.time ?? []).reduce(0) { $0 + $1.minutes }
            }
        }
    }

    func copies() throws -> [TimeCopy] {
        try desk.context.fetch(FetchDescriptor<TimeCopy>())
    }
}

/// Two entries of 30 minutes without a task.
@MainActor
private func twoEntries(in desk: CopyDesk) throws -> (first: TimeEntry, second: TimeEntry) {
    try (desk.entry(0, 30, on: nil), desk.entry(60, 90, on: nil))
}

@MainActor
@Test func `when part of a copied day gets a task, the copy shrinks by it, so no minute is twice`() async throws {
    let desk = try CopyDesk()
    let entries = try twoEntries(in: desk)
    try await desk.desk.write()
    #expect(desk.minutes() == [60, 0])

    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.desk.write()
    #expect(desk.minutes() == [30, 30])
    try await desk.desk.write()
    #expect(desk.minutes() == [30, 30])
    #expect(try desk.failure() == nil)

    // Without its task again, its time stays in this app alone.
    try desk.give(entries.first, nil)
    try await desk.desk.write()
    #expect(desk.minutes() == [30, 0])
}

@MainActor
@Test(arguments: [false, true])
func `a shrink that got no answer or a refusal is right by the next write`(isMade: Bool) async throws {
    let desk = try CopyDesk()
    let entries = try twoEntries(in: desk)
    try await desk.desk.write()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    if isMade {
        desk.app.loseAnswer(to: "editTime")
    } else {
        desk.app.fail("editTime", with: IssueTrackerError.refused)
    }
    try await desk.desk.write()
    #expect(desk.minutes().first == (isMade ? 30 : 60))
    #expect(try desk.failure() != nil)

    try await desk.desk.write()
    #expect(desk.minutes() == [30, 30])
    #expect(try desk.failure() == nil)
    #expect(try desk.copies().map(\.triedSeconds) == [nil])
}

@MainActor
@Test(arguments: [false, true])
func `an add whose answer was lost before is shrunk when it got there, and never sent when it did not`(
    isMade: Bool,
) async throws {
    let desk = try CopyDesk()
    let entries = try twoEntries(in: desk)
    if isMade {
        desk.app.loseAnswer(to: "logTime")
    } else {
        desk.app.fail("logTime", with: IssueTrackerError.noAnswer)
    }
    try await desk.desk.write()
    #expect(try desk.copies().map(\.isOutcomeUnknown) == [true])
    #expect(desk.minutes() == [isMade ? 60 : 0, 0])

    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    for _ in 0 ..< 2 {
        try await desk.desk.write()
        #expect(desk.minutes() == [isMade ? 30 : 0, 30])
    }
    #expect(try desk.copies().map(\.sentSeconds) == (isMade ? [1800] : []))
}

@MainActor
@Test(arguments: [false, true])
func `a copy that grew without an answer is shrunk from what may be there`(isMade: Bool) async throws {
    let desk = try CopyDesk()
    let first = try desk.entry(0, 30, on: nil)
    try await desk.desk.write()
    try desk.entry(60, 90, on: nil)
    if isMade {
        desk.app.loseAnswer(to: "editTime")
    } else {
        desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
    }
    try await desk.desk.write()
    #expect(desk.minutes() == [isMade ? 60 : 30, 0])
    #expect(try desk.copies().map(\.mostSeconds) == [3600])

    try desk.close()
    try desk.give(first, TasksAppDesk.footer)
    try await desk.desk.write()
    #expect(desk.minutes() == [30, 30])
    #expect(try desk.failure() == nil)
}

/// What becomes of a copied day of 30 and 30 minutes, and what the copy says then.
enum ClosedChange: CaseIterable {
    case shorter, longer, more, oneDeleted, allDeleted

    var minutesThere: Int {
        switch self {
        case .shorter: 40
        case .longer, .more: 60
        case .oneDeleted: 30
        case .allDeleted: 0
        }
    }
}

@MainActor
@Test(arguments: ClosedChange.allCases)
func `once closed a copy follows time that goes and never time that comes`(change: ClosedChange) async throws {
    let desk = try CopyDesk()
    let entries = try twoEntries(in: desk)
    try await desk.desk.write()
    try desk.close()
    switch change {
    case .shorter: entries.first.end = at(10)
    case .longer: entries.first.end = at(55)
    case .more: try desk.entry(120, 150, on: nil)
    case .oneDeleted: desk.desk.context.delete(entries.first)
    case .allDeleted: [entries.first, entries.second].forEach(desk.desk.context.delete)
    }
    try desk.desk.context.save()

    try await desk.desk.write()
    #expect(desk.minutes() == [change.minutesThere, 0])
    #expect(try desk.copies().count == (change == .allDeleted ? 0 : 1))
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `a copy he changed there by hand is not shrunk over his number, and says so`() async throws {
    let desk = try CopyDesk()
    let entries = try twoEntries(in: desk)
    try await desk.desk.write()
    desk.app.change { state in
        let place = state.tasks.firstIndex { $0.id == restTask }
        state.tasks[place ?? 0].time[0].minutes = 75
    }
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)

    try await desk.desk.write()
    #expect(desk.minutes() == [75, 30])
    #expect(try desk.failure() == .changedThere)
}

// MARK: - What never got there

@MainActor
private extension CopyDesk {
    /// The first day that never got to `account`, in days after nine's, looked at `days` later.
    func leftOut(after days: Double) throws -> Int? {
        try roster.firstDayLeftOut(of: webShop, in: desk.account, now: at(days * 1440 + 60), calendar: prague)
            .map { prague.dateComponents([.day], from: nineDay, to: $0).day ?? 0 }
    }
}

@MainActor
@Test func `time that waited when the project changed its tracker is named from its first day on`() async throws {
    let desk = try CopyDesk()
    desk.app.change { $0.isAllowed = false }
    let first = try desk.entry(1440, 1470, on: nil)
    let second = try desk.entry(2 * 1440, 2 * 1440 + 30, on: nil)
    try await desk.desk.write(at: at(3 * 1440))
    // While it still waits to be copied, nothing is left out.
    #expect(try desk.leftOut(after: 3) == nil)

    try desk.close()
    #expect(try desk.leftOut(after: 3) == 1)
    try desk.give(first, TasksAppDesk.footer)
    #expect(try desk.leftOut(after: 3) == 2)
    try desk.give(second, TasksAppDesk.footer)
    #expect(try desk.leftOut(after: 3) == nil)
}

@MainActor
@Test func `time without a task is not named on the day he switched it on, nor without a place`() throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: nil)
    try desk.close()
    #expect(try desk.leftOut(after: 0) == nil)
    #expect(try desk.leftOut(after: 1) == 0)
    try desk.roster.stop(desk.webShop)
    #expect(try desk.leftOut(after: 1) == nil)
}

/// Known limit: a tracker changed before version 21 has no instant of that change, so a write that got through
/// ends the note.
@MainActor
@Test func `with no instant of the change, nothing is named once a later write got through`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: nil)
    try desk.close()
    #expect(try desk.leftOut(after: 2) == 0)
    try await desk.desk.write(at: at(2 * 1440))
    #expect(desk.minutes() == [0, 0])
    #expect(try desk.leftOut(after: 2) == nil)
}

@MainActor
@Test func `a day whose copy is there in full is not named, and one that is there in part is`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: nil)
    try await desk.desk.write()
    try desk.close()
    #expect(try desk.leftOut(after: 1) == nil)
    try desk.entry(60, 90, on: nil)
    #expect(try desk.leftOut(after: 1) == 0)
}
