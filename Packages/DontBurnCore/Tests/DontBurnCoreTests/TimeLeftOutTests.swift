@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #286: the note about time that never got to the Tasks app looks at the
// hours from the day copying was switched on until the tracker changed, and
// stays until each of them has a task or is gone.

private let day = 1440.0

@MainActor
private extension CopyDesk {
    /// The Tasks app becomes the project's own tracker `time` minutes after nine.
    func own(at time: Double) throws {
        webShop.choose(.account(desk.account.id), among: [desk.account], at: at(time))
        webShop.trackerScope = "acme-web"
        try desk.context.save()
    }

    func give(_ entry: TimeEntry, _ task: DontBurnCore.Issue = TasksAppDesk.footer) throws {
        try entry.link(fitting: task)
        try desk.context.save()
    }

    /// The first day the note names, in days after nine's, looked at `days` later.
    func named(after days: Double) throws -> Int? {
        try roster.firstDayLeftOut(of: webShop, in: desk.account, now: at(days * day + 300), calendar: prague)
            .map { prague.dateComponents([.day], from: nineDay, to: $0).day ?? 0 }
    }
}

@MainActor
@Test func `the note outlives later writes and goes once each hour has a task or is gone`() async throws {
    let desk = try CopyDesk()
    let first = try desk.entry(0, 60, on: nil)
    let second = try desk.entry(day, day + 60, on: nil)
    try desk.own(at: 2 * day)
    // The day copying was switched on counts.
    #expect(try desk.named(after: 2) == 0)
    for later in [2.0, 3, 40] {
        try await desk.desk.write(at: at(later * day))
        #expect(try desk.named(after: later) == 0)
    }

    try desk.give(first)
    #expect(try desk.named(after: 40) == 1)
    desk.desk.context.delete(second)
    try desk.desk.context.save()
    #expect(try desk.named(after: 40) == nil)
}

@MainActor
@Test func `it shows on the very day of the change`() throws {
    let desk = try CopyDesk()
    try desk.entry(0, 60, on: nil)
    try desk.own(at: 90)
    #expect(try desk.named(after: 0) == 0)
}

@MainActor
@Test(arguments: [100, day, 20 * day])
func `time worked after the change never brings it up`(start: Double) async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 60, on: nil)
    try await desk.desk.write(at: at(70))
    try desk.own(at: 90)
    #expect(try desk.named(after: 0) == nil)
    try desk.entry(start, start + 60, on: nil)
    #expect(try desk.named(after: 21) == nil)
}

@MainActor
@Test(arguments: [(90, 0), (30.5, nil)] as [(Double, Int?)])
func `of an entry that spans the change only the time before counts, from a minute on`(
    change: Double, named: Int?,
) throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(30, 180, on: nil)
    try desk.own(at: change)
    #expect(try desk.named(after: 1) == named)
    try desk.give(entry)
    #expect(try desk.named(after: 1) == nil)
}

@MainActor
@Test func `an entry that runs through the change counts once it ended`() throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(30, nil, on: nil)
    try desk.own(at: 90)
    entry.end = at(180)
    try desk.desk.context.save()
    #expect(try desk.named(after: 1) == 0)
}

@MainActor
@Test(arguments: [0, 1])
func `an entry over midnight counts from the day copying was switched on`(since: Int) throws {
    let desk = try CopyDesk(copies: false)
    try desk.copy(desk.webShop, at: at(Double(since) * day))
    // From 23:00 to 1:00.
    let entry = try desk.entry(13 * 60, 15 * 60, on: nil)
    try desk.own(at: 2 * day)
    #expect(try desk.named(after: 2) == since)
    try desk.give(entry)
    #expect(try desk.named(after: 2) == nil)
}

@MainActor
@Test func `time of before copying was switched on is not named`() throws {
    let desk = try CopyDesk(copies: false)
    try desk.copy(desk.webShop, at: at(day))
    try desk.entry(0, 60, on: nil)
    try desk.own(at: 2 * day)
    #expect(try desk.named(after: 2) == nil)
}

@MainActor
@Test func `on another tracker it is silent, and back again it counts up to the new change`() throws {
    let desk = try CopyDesk()
    let first = try desk.entry(0, 60, on: nil)
    try desk.own(at: day)
    #expect(try desk.named(after: 1) == 0)

    desk.webShop.choose(.account(desk.desk.desk.issues.jira.id), among: [desk.desk.desk.issues.jira], at: at(2 * day))
    try desk.desk.context.save()
    #expect(try desk.place()?.becameOwnAt == nil)
    #expect(try desk.named(after: 2) == nil)
    try desk.entry(3 * day, 3 * day + 60, on: nil)

    try desk.own(at: 4 * day)
    try desk.give(first)
    #expect(try desk.named(after: 4) == 3)
}

@MainActor
@Test func `back on another tracker long enough to be copied, nothing is left to name`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 60, on: nil)
    try desk.own(at: day)
    desk.webShop.choose(.none, among: [], at: at(2 * day))
    try desk.desk.context.save()
    try await desk.desk.write(at: at(2 * day))
    try desk.own(at: 3 * day)
    #expect(try desk.named(after: 3) == nil)
}

@MainActor
@Test func `choosing the same tracker again keeps the instant of the change`() throws {
    let desk = try CopyDesk()
    try desk.own(at: 90)
    try desk.own(at: 5 * day)
    #expect(try desk.place()?.becameOwnAt == at(90))
}

@MainActor
@Test func `a project that never copied, or whose place is gone, has no note`() throws {
    let never = try CopyDesk(copies: false)
    try never.entry(0, 60, on: nil)
    try never.own(at: day)
    #expect(try never.named(after: 2) == nil)

    let removed = try CopyDesk()
    try removed.entry(0, 60, on: nil)
    try removed.own(at: day)
    try TrackerAccountRoster(context: removed.desk.context, secrets: InMemorySecrets()).remove(removed.desk.account)
    #expect(try removed.desk.context.fetchCount(FetchDescriptor<TimeCopyPlace>()) == 0)
}

@MainActor
@Test(arguments: [(0, 0), (120, nil)] as [(Double, Int?)])
func `agents' time he accepted counts when it began before the change`(start: Double, named: Int?) throws {
    let desk = try CopyDesk()
    let accepted = AcceptedProposal(day: nineDay, projectID: desk.webShop.id, issueKey: "ACM-412")
    accepted.minutes = 25
    accepted.start = at(start)
    desk.desk.context.insert(accepted)
    try desk.own(at: 90)
    #expect(try desk.named(after: 1) == named)
}

@MainActor
@Test func `copied time that moved to a ticket since is there, so it is not named`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 60, on: nil)
    try await desk.desk.write()
    try desk.roster.stop(desk.webShop)
    try desk.give(entry, SampleData.issues[0])
    try desk.copy(desk.webShop)
    try desk.own(at: day)
    #expect(try desk.named(after: 1) == nil)
}
