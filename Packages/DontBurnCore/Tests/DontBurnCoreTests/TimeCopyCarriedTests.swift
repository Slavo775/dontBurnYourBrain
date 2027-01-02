@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #287: what was sent to a task, or copied, before the Tasks app was
// removed and connected again, or before time moved to a ticket, is still
// known after it. So the minutes there equal the minutes worked.

private let ticket = SampleData.issues[0]

/// The tracker of Web shop while its time is copied.
enum TrackerBeside: CaseIterable {
    case jira, none
}

@MainActor
private extension CopyDesk {
    var context: ModelContext {
        desk.context
    }

    func account() throws -> TrackerAccount {
        try #require(context.fetch(FetchDescriptor<TrackerAccount>()).first { $0.kind == .tasksApp })
    }

    /// Web shop takes its tasks from the Tasks app's project Acme web from `start` minutes after nine on.
    func own(from start: Double = 0) throws {
        try webShop.useTracker(account(), at: at(start))
        webShop.trackerScope = "acme-web"
        try context.save()
    }

    /// Removes the Tasks app and connects the same tasks again.
    func reconnect() throws {
        let accounts = TrackerAccountRoster(context: context, secrets: InMemorySecrets())
        try accounts.remove(account())
        try accounts.connectTasksApp(at: acmeTasksAddress, scopes: [])
    }

    /// Has Web shop work with `tracker`, and its time copied from nine's day on.
    func copyBeside(_ tracker: TrackerBeside) throws {
        webShop.useTracker(tracker == .jira ? desk.desk.issues.jira : nil)
        try roster.start(webShop, in: "acme-web", of: account(), at: nine, calendar: prague)
    }

    /// Writes twice, since a second write must change nothing, and gives the
    /// minutes of his on each task that has some, as `T-1 50`.
    func written() async throws -> [String] {
        try await desk.write()
        let first = hours()
        try await desk.write()
        #expect(hours() == first)
        return first
    }

    func hours(ofAgents: Bool = false) -> [String] {
        app.change { state in
            state.tasks.compactMap { task in
                let time = task.time.filter { ($0.kind == "agent") == ofAgents }
                return time.isEmpty ? nil : "\(task.id) \(time.reduce(0) { $0 + $1.minutes })"
            }.sorted()
        }
    }

    /// Every minute of his there.
    func total() -> Int {
        hours().compactMap { Int($0.split(separator: " ").last ?? "") }.reduce(0, +)
    }

    func give(_ entry: TimeEntry, _ issue: DontBurnCore.Issue?) throws {
        try entry.link(fitting: issue)
        try context.save()
    }
}

// MARK: - Connected again

@MainActor
@Test(arguments: TrackerBeside.allCases, [TasksAppDesk.nightlyImport, TasksAppDesk.footer])
func `an entry on a task is there once after connecting again and copying the same day`(
    tracker: TrackerBeside, task: DontBurnCore.Issue,
) async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    try desk.entry(0, 50, on: task)
    #expect(try await desk.written() == ["\(task.key) 50"])

    try desk.reconnect()
    try desk.copyBeside(tracker)
    #expect(try await desk.written() == ["\(task.key) 50"])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test(arguments: TrackerBeside.allCases)
func `back on the Tasks app, the entry that gets its task anew is there once`(tracker: TrackerBeside) async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    let entry = try desk.entry(0, 50, on: TasksAppDesk.footer)
    _ = try await desk.written()
    try desk.reconnect()
    try desk.copyBeside(tracker)
    _ = try await desk.written()

    try desk.own(from: 300)
    #expect(try await desk.written() == ["T-1 50"])
    try desk.give(entry, TasksAppDesk.footer)
    #expect(try await desk.written() == ["T-1 50"])
    #expect(try desk.desk.row("T-1", since: nineDay).worklogState == .sent)
}

@MainActor
@Test(arguments: TrackerBeside.allCases)
func `an entry that grew after connecting again brings only its new minutes`(tracker: TrackerBeside) async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    let entry = try desk.entry(0, 50, on: TasksAppDesk.nightlyImport)
    _ = try await desk.written()
    try desk.reconnect()
    try desk.copyBeside(tracker)
    _ = try await desk.written()

    entry.end = at(70)
    try desk.context.save()
    _ = try await desk.written()
    #expect(desk.total() == 70)
    #expect(try desk.failure() == nil)
}

@MainActor
@Test(arguments: TrackerBeside.allCases)
func `an entry on a task that was never sent is copied once`(tracker: TrackerBeside) async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    try desk.entry(0, 50, on: TasksAppDesk.nightlyImport)
    try desk.reconnect()
    try desk.copyBeside(tracker)
    _ = try await desk.written()
    #expect(desk.total() == 50)
}

@MainActor
@Test func `connected again twice, and with two entries on one task, each minute is there once`() async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    try desk.entry(0, 50, on: TasksAppDesk.nightlyImport)
    try desk.entry(60, 90, on: TasksAppDesk.nightlyImport)
    try desk.entry(100, 120, on: nil)
    #expect(try await desk.written() == ["T-5 80"])
    for _ in 0 ..< 2 {
        try desk.reconnect()
        try desk.copyBeside(.none)
        #expect(try await desk.written() == ["T-5 80", "T-6 20"])
    }
}

@MainActor
@Test func `what was sent before connecting again reads as sent in Time review`() async throws {
    let desk = try CopyDesk(copies: false)
    try desk.own()
    try desk.entry(0, 50, on: TasksAppDesk.nightlyImport)
    _ = try await desk.written()
    try desk.reconnect()
    try desk.copyBeside(.jira)
    _ = try await desk.written()
    #expect(try desk.desk.row("T-5", since: nineDay).worklogState == .sent)
}

@MainActor
@Test func `what was sent to the Jira of another sign-in is never taken for the new one's`() throws {
    let desk = try CopyDesk(copies: false)
    let accounts = TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets())
    let add = { (email: String) in
        try accounts.addJira(
            siteAddress: "https://globex.example", email: email, token: "stand-in", displayName: "Globex",
        )
    }
    let first = try add("first@globex")
    let push = WorklogPush(
        day: nineDay, projectID: desk.webShop.id, issueKey: ticket.key, trackerAccountID: first.id,
    )
    desk.context.insert(push)
    try accounts.remove(first)
    let second = try add("second@globex")
    #expect(push.trackerAccountID != first.id)
    #expect(push.trackerAccountID != second.id)
}

// MARK: - Time that moved to a ticket while copying was off

@MainActor
private extension CopyDesk {
    /// Web shop on Jira with 50 and 30 minutes copied, the 30 on `issue`. Then copying goes off.
    func copiedAndOff(short issue: DontBurnCore.Issue?) async throws -> TimeEntry {
        let long = try entry(0, 50, on: nil)
        try entry(60, 90, on: issue)
        _ = try await written()
        #expect(total() == 80)
        try roster.stop(webShop)
        return long
    }
}

@MainActor
@Test(arguments: [nil, ticket])
func `minutes moved to a ticket stay there once the Tasks app is the own tracker`(
    short: DontBurnCore.Issue?,
) async throws {
    let desk = try CopyDesk()
    let long = try await desk.copiedAndOff(short: short)
    try desk.give(long, ticket)
    try desk.own(from: 300)
    _ = try await desk.written()
    #expect(desk.total() == 80)

    // On a task now, they leave the copy.
    try desk.give(long, TasksAppDesk.footer)
    #expect(try await desk.written().contains("T-1 50"))
    #expect(desk.total() == 80)
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `moved to a ticket and then deleted, the minutes go`() async throws {
    let desk = try CopyDesk()
    let long = try await desk.copiedAndOff(short: nil)
    try desk.give(long, ticket)
    try desk.own(from: 300)
    _ = try await desk.written()
    desk.context.delete(long)
    try desk.context.save()
    #expect(try await desk.written() == ["T-6 30"])
}

@MainActor
@Test func `agents' time never stands in for his that is gone`() async throws {
    let desk = try CopyDesk()
    let long = try await desk.copiedAndOff(short: nil)
    let accepted = AcceptedProposal(day: nineDay, projectID: desk.webShop.id, issueKey: ticket.key)
    accepted.minutes = 50
    accepted.start = at(0)
    desk.context.insert(accepted)
    desk.context.delete(long)
    try desk.own(from: 300)
    #expect(try await desk.written() == ["T-6 30"])
    #expect(desk.hours(ofAgents: true).isEmpty)
}
