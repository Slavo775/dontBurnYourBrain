@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #281: the Tasks app is removed in Settings and connected again. The
// copies are the same tasks', so a day that goes on is not there twice.

private let otherFolder = "0000000000000002"

@MainActor
private extension CopyDesk {
    var accounts: TrackerAccountRoster {
        TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets())
    }

    /// Connects the tasks of `folder`, and has the time of Web shop go there again.
    @discardableResult
    func connect(_ folder: String = acmeFolder, copies: Bool = true) throws -> TrackerAccount {
        app.change { $0.folder = folder }
        let account = try accounts.connectTasksApp(at: "tasks-app://\(folder)", scopes: [])
        if copies {
            try roster.start(webShop, in: "acme-web", of: account, at: nine, calendar: prague)
        }
        return account
    }

    /// The minutes of each entry on what the copies made.
    func copied() -> [Int] {
        app.change { state in state.tasks.dropFirst(5).flatMap(\.time).map(\.minutes).sorted() }
    }

    func holders() throws -> Set<UUID> {
        try Set(desk.context.fetch(FetchDescriptor<TimeCopy>()).map(\.trackerAccountID))
    }
}

@MainActor
@Test(arguments: [false, true])
func `connected again the same day, a copied day is there once, also with more time`(hasMore: Bool) async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: nil)
    try await desk.desk.write()
    try desk.accounts.remove(desk.desk.account)
    let account = try desk.connect()
    if hasMore {
        try desk.entry(60, 90, on: nil)
    }

    for _ in 0 ..< 2 {
        try await desk.desk.write()
        #expect(desk.copied() == [hasMore ? 60 : 30])
    }
    #expect(try desk.holders() == [account.id])
}

@MainActor
@Test(arguments: [false, true])
func `other tasks never take the copies, and the first ones find theirs again`(isRemovedFirst: Bool) async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: nil)
    try await desk.desk.write()
    let mine = desk.app.change { $0.tasks }
    if isRemovedFirst {
        try desk.accounts.remove(desk.desk.account)
    }

    // Other tasks, where nothing was copied yet.
    let other = try desk.connect(otherFolder)
    #expect(try !desk.holders().contains(other.id))
    desk.app.change { $0.tasks.removeLast() }
    try await desk.desk.write()
    #expect(desk.copied() == [30])
    #expect(try desk.holders().count == 2)

    // Back to the first ones, with more time.
    desk.app.change { $0.tasks = mine }
    try desk.entry(60, 90, on: nil)
    let first = try desk.connect()
    try await desk.desk.write()
    #expect(desk.copied() == [60])
    #expect(try desk.holders().contains(first.id))
    #expect(try desk.holders().count == 2)
}

@MainActor
@Test func `only the Tasks app takes copies, and only one account of it is there`() throws {
    // So no sign-in on Jira or Trello ever has a copy that another one could take.
    #expect(TrackerKind.allCases.filter { $0.capabilities.contains(.keepAnyTime) } == [.tasksApp])
    let desk = try CopyDesk()
    let again = try desk.accounts.connectTasksApp(at: acmeTasksAddress, scopes: [])
    #expect(again.id == desk.desk.account.id)
    try desk.connect(otherFolder, copies: false)
    let accounts = try desk.desk.context.fetch(FetchDescriptor<TrackerAccount>())
    #expect(accounts.filter { $0.kind == .tasksApp }.map(\.baseAddress) == ["tasks-app://\(otherFolder)"])
}

@MainActor
@Test func `another sign-in at the same address takes nothing of the one that was removed`() throws {
    let desk = try CopyDesk()
    let add = { (email: String) in
        try desk.accounts.addJira(
            siteAddress: "https://globex.example", email: email, token: "stand-in", displayName: "Globex",
        )
    }
    let first = try add("first@globex")
    // No choice of the app makes this one: a copy at a Jira account.
    let place = TimeCopyPlace(projectID: desk.webShop.id, trackerAccountID: first.id, scope: "", since: nineDay)
    desk.desk.context.insert(TimeCopy(day: nineDay, topicKey: "", isAgents: false, place: place))
    let second = try add("second@globex")
    try desk.accounts.remove(first)
    let third = try add("third@globex")

    let holders = try desk.holders()
    #expect(holders.count == 1)
    #expect(holders.isDisjoint(with: [first.id, second.id, third.id]))
}
