@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #288: time sent to a task whose answer was lost, before the Tasks app
// was removed and connected again. It is looked for before the project's time
// is copied, so it is there once, whether or not it arrived.

private let oneDay = 1440.0

@MainActor
private extension CopyDesk {
    /// The account of the Tasks app there is now.
    var account: TrackerAccount {
        get throws {
            try #require(desk.context.fetch(FetchDescriptor<TrackerAccount>()).first { $0.kind == .tasksApp })
        }
    }

    var accounts: TrackerAccountRoster {
        TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets())
    }

    /// The minutes on each task that has some, as `T-5 50`.
    func hours() -> [String] {
        app.change { state in
            state.tasks.filter { !$0.time.isEmpty }.map { task in
                "\(task.id) \(task.time.reduce(0) { $0 + $1.minutes })"
            }.sorted()
        }
    }

    /// Whether the answer of each add that is kept was lost.
    func lost() throws -> [Bool] {
        try desk.context.fetch(FetchDescriptor<WorklogPush>()).map(\.isOutcomeUnknown)
    }

    func waitsSince() throws -> [Date] {
        try desk.context.fetch(FetchDescriptor<TimeCopyPlace>()).map(\.waitsSince)
    }

    /// Sends 50 minutes of Web shop on T-5 while the Tasks app is its
    /// tracker, and loses the answer, after they arrived or not.
    @discardableResult
    func loseSend(arrived: Bool) async throws -> TimeEntry {
        try webShop.useTracker(account, at: at(0))
        webShop.trackerScope = "acme-web"
        let entry = try entry(0, 50, on: TasksAppDesk.nightlyImport)
        app.change { $0.failures["logTime"] = (IssueTrackerError.noAnswer, arrived) }
        try await desk.write()
        #expect(try lost() == [true])
        #expect(hours() == (arrived ? ["T-5 50"] : []))
        return entry
    }

    /// Removes the Tasks app and connects it again, with Web shop on `tracker`.
    func reconnect(with tracker: TrackerAccount? = nil) throws {
        try accounts.remove(account)
        try accounts.connectTasksApp(at: acmeTasksAddress, scopes: [])
        webShop.useTracker(tracker)
        try desk.context.save()
    }

    func switchOn() throws {
        try roster.start(webShop, in: "acme-web", of: account, at: nine, calendar: prague)
    }

    /// Writes more than once, since what a first write leaves wrong a later one may mend, or double.
    func writeThrice(at now: Date = at(600), expecting hours: [String]) async throws {
        for _ in 0 ..< 3 {
            try await desk.write(at: now)
            #expect(self.hours() == hours)
        }
    }
}

@MainActor
@Test(arguments: [true, false], [true, false])
func `time whose send got no answer is there once after connecting again`(
    arrived: Bool, isOnJira: Bool,
) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: arrived)
    try desk.reconnect(with: isOnJira ? desk.desk.desk.issues.jira : nil)
    try desk.switchOn()
    // One that did not arrive goes as a copy, to a task of the project he chose.
    try await desk.writeThrice(expecting: [arrived ? "T-5 50" : "T-6 50"])
    #expect(try desk.lost() == (arrived ? [false] : []))
}

@MainActor
@Test(arguments: [true, false])
func `an entry that grew after its send was lost has all its minutes there once`(arrived: Bool) async throws {
    let desk = try CopyDesk(copies: false)
    let entry = try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.switchOn()
    entry.end = at(70)
    try desk.desk.context.save()
    try await desk.writeThrice(expecting: arrived ? ["T-5 50", "T-6 20"] : ["T-6 70"])
}

@MainActor
@Test(arguments: [true, false], [IssueTrackerError.noAnswer, .unreachable, .busy])
func `without an answer about a lost send its day waits for weeks, and then is there once`(
    arrived: Bool, error: IssueTrackerError,
) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.switchOn()
    try desk.entry(60, 80, on: nil)
    let before = desk.hours()
    for day in [0.5, 30, 31] {
        desk.app.fail("get", with: error)
        try await desk.desk.write(at: at(day * oneDay))
        #expect(desk.hours() == before)
        #expect(try desk.lost() == [true])
        #expect(try desk.waitsSince() == [nineDay])
    }
    let later = at(60 * oneDay)
    try await desk.writeThrice(at: later, expecting: arrived ? ["T-5 50", "T-6 20"] : ["T-6 50", "T-7 20"])
    #expect(try desk.waitsSince() == [prague.startOfDay(for: later)])
}

@MainActor
@Test(arguments: [true, false])
func `while only the task of a lost send can't be read, the other time goes on`(arrived: Bool) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.switchOn()
    // Without a task, on the same day and 30 days later.
    try desk.entry(60, 80, on: nil)
    try desk.entry(30 * oneDay, 30 * oneDay + 15, on: nil)
    for _ in 0 ..< 2 {
        desk.app.fail("get", with: IssueTrackerError.unexpectedResponse)
        try await desk.desk.write(at: at(31 * oneDay))
        #expect(desk.hours() == (arrived ? ["T-5 50", "T-6 35"] : ["T-6 35"]))
        #expect(try desk.lost() == [true])
        #expect(try desk.waitsSince() == [nineDay])
    }
    try await desk.writeThrice(
        at: at(50 * oneDay), expecting: arrived ? ["T-5 50", "T-6 35"] : ["T-6 35", "T-7 50"],
    )
}

@MainActor
@Test(arguments: [true, false])
func `a lost send to a task he deleted there goes as a copy`(arrived: Bool) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.switchOn()
    desk.app.change { $0.tasks.removeAll { $0.id == "T-5" } }
    for _ in 0 ..< 3 {
        try await desk.desk.write()
        #expect(desk.app.change { state in state.tasks.flatMap(\.time).map(\.minutes) } == [50])
    }
}

/// How Web shop is once the Tasks app was removed, with no time copied.
private enum NoCopy: CaseIterable {
    case neverCopied, switchedOff, withoutTasksApp
}

@MainActor
@Test(arguments: NoCopy.allCases)
private func `a project that copies nothing asks nothing about a lost send`(reason: NoCopy) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: false)
    try desk.reconnect()
    switch reason {
    case .neverCopied: break
    case .switchedOff:
        try desk.switchOn()
        try desk.roster.stop(desk.webShop)
    case .withoutTasksApp: try desk.accounts.remove(desk.account)
    }
    let calls = desk.app.calls.count
    try await desk.writeThrice(expecting: [])
    #expect(desk.app.calls.count == calls)
    #expect(try desk.lost() == [true])
}

@MainActor
@Test(arguments: [true, false])
func `with the Tasks app as its own tracker again, a lost send is there once it has its task again`(
    arrived: Bool,
) async throws {
    let desk = try CopyDesk(copies: false)
    let entry = try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.webShop.useTracker(desk.account)
    desk.webShop.trackerScope = "acme-web"
    try desk.desk.context.save()
    // Its link lost the account with the removal, so nothing more goes by itself before he gives it again.
    try await desk.writeThrice(expecting: arrived ? ["T-5 50"] : [])
    try entry.link(fitting: TasksAppDesk.nightlyImport)
    try desk.desk.context.save()
    try await desk.writeThrice(expecting: ["T-5 50"])
    #expect(desk.app.operations.filter { $0 == "logTime" }.count == (arrived ? 1 : 2))
}

@MainActor
@Test(arguments: [true, false])
func `removed while a lost send is looked for, nothing is written and it is there once later`(
    arrived: Bool,
) async throws {
    let desk = try CopyDesk(copies: false)
    try await desk.loseSend(arrived: arrived)
    try desk.reconnect()
    try desk.switchOn()
    let before = desk.hours()
    let program = InterruptedTasksApp(desk.app, before: "get") { try desk.accounts.remove(desk.account) }
    try await desk.desk.sender(through: program).write([nineDay], since: nineDay, calendar: prague) { at(600) }
    #expect(desk.hours() == before)
    #expect(try desk.lost() == [true])

    try desk.accounts.connectTasksApp(at: acmeTasksAddress, scopes: [])
    try desk.switchOn()
    try await desk.writeThrice(expecting: [arrived ? "T-5 50" : "T-6 50"])
}
