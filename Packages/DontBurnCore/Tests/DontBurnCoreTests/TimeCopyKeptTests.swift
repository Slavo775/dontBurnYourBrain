@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #281: the Tasks app is removed in Settings, connected again, and then
// becomes the tracker of a project whose time was copied there. What is there
// is still taken back, and nothing is copied before he switches it on again.

private let otherFolder = "0000000000000002"
private let prices = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-2", title: "Update the prices")

@MainActor
private extension CopyDesk {
    /// The account of the Tasks app there is now.
    var account: TrackerAccount {
        get throws {
            try #require(desk.context.fetch(FetchDescriptor<TrackerAccount>()).first { $0.kind == .tasksApp })
        }
    }

    func disconnect() throws {
        try TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets()).remove(account)
    }

    @discardableResult
    func connect(_ folder: String = acmeFolder) throws -> TrackerAccount {
        app.change { $0.folder = folder }
        return try TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets())
            .connectTasksApp(at: "tasks-app://\(folder)", scopes: [])
    }

    /// Has the time of `project` go to the tasks that are connected now, from the day of `now` on.
    func switchOn(_ project: Project? = nil, at now: Date = nine) throws {
        try roster.start(project ?? webShop, in: "acme-web", of: account, at: now, calendar: prague)
    }

    /// The Tasks app is the own tracker of `project` from now on.
    func close(_ project: Project? = nil) throws {
        try (project ?? webShop).useTracker(account)
        (project ?? webShop).trackerScope = "acme-web"
        try desk.context.save()
    }

    func give(_ entry: TimeEntry, _ task: DontBurnCore.Issue) throws {
        try entry.link(fitting: task)
        try desk.context.save()
    }

    /// Writes twice, since what a first write leaves wrong a second may mend, or double.
    func writeTwice(at now: Date = at(600)) async throws {
        for _ in 0 ..< 2 {
            try await desk.write(at: now)
        }
    }

    /// The minutes on each task that has some, as `T-1 30`.
    func hours() -> [String] {
        app.change { state in
            state.tasks.filter { !$0.time.isEmpty }.map { task in
                "\(task.id) \(task.time.reduce(0) { $0 + $1.minutes })"
            }.sorted()
        }
    }

    func places() throws -> [TimeCopyPlace] {
        try desk.context.fetch(FetchDescriptor<TimeCopyPlace>())
    }

    /// Two entries of 30 minutes without a task, both copied, the first given back.
    func copyTwo() async throws -> (first: TimeEntry, second: TimeEntry) {
        let entries = try (entry(0, 30, on: nil), entry(60, 90, on: nil))
        try await desk.write()
        #expect(hours() == ["T-6 60"])
        return entries
    }
}

@MainActor
@Test(arguments: [false, true])
func `connected again as the project's own tracker, part of a copied day is there once`(
    wasOwnBefore: Bool,
) async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    if wasOwnBefore {
        try desk.close()
        try await desk.desk.write()
    }
    try desk.disconnect()
    try desk.connect()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-6 30"])

    try desk.give(entries.second, prices)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-2 30"])
}

@MainActor
@Test func `a part that got its task before the Tasks app was removed stays there once`() async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    try desk.disconnect()
    try desk.connect()
    try desk.close()
    try desk.give(entries.second, prices)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-2 30"])
}

@MainActor
@Test(arguments: [false, true])
func `after other tasks were connected in between, the first ones have each minute once`(
    isCopiedThere: Bool,
) async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    let mine = desk.app.change { $0.tasks }
    try desk.connect(otherFolder)
    desk.app.change { $0.tasks.removeLast() }
    if isCopiedThere {
        try desk.switchOn()
    }
    try await desk.writeTwice()
    #expect(desk.hours() == (isCopiedThere ? ["T-6 60"] : []))

    desk.app.change { $0.tasks = mine }
    try desk.connect()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-6 30"])
}

@MainActor
@Test func `switched on again the same day, a day that grew shrinks by what gets a task`() async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    try desk.disconnect()
    try desk.connect()
    try desk.switchOn()
    try desk.entry(120, 140, on: nil)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-6 80"])
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-6 50"])
}

@MainActor
@Test func `each of two projects has its own time there once after connecting again`() async throws {
    let desk = try CopyDesk()
    let mobile = Project(name: "Mobile app", workspace: desk.webShop.workspace)
    desk.desk.context.insert(mobile)
    try desk.switchOn(mobile)
    let entries = try await desk.copyTwo()
    try desk.entry(200, 250, on: nil, of: mobile)
    try await desk.desk.write()
    let before = desk.app.change { state in state.tasks.flatMap(\.time).map(\.minutes).sorted() }
    #expect(before == [50, 60])

    try desk.disconnect()
    try desk.connect()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    // Mobile app stays as it was, on its own tracker.
    #expect(desk.app.change { state in state.tasks.flatMap(\.time).map(\.minutes).sorted() } == [30, 30, 50])
}

/// Known limit: switched off, what was written stays, and nothing of it is looked at again.
@MainActor
@Test func `copies switched off before the Tasks app was removed stay as they are`() async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    try desk.roster.stop(desk.webShop)
    try desk.disconnect()
    try desk.connect()
    try desk.close()
    try desk.give(entries.first, TasksAppDesk.footer)
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-1 30", "T-6 60"])
}

// MARK: - What a kept place does not do

@MainActor
@Test func `connected again, nothing is copied before he switches it on`() async throws {
    let desk = try CopyDesk()
    let entries = try await desk.copyTwo()
    try desk.disconnect()
    let account = try desk.connect()
    #expect(try TimeCopyRoster.place(of: desk.webShop, in: account, among: desk.places()) == nil)
    #expect(try desk.places().count == 1)

    try desk.entry(120, 140, on: nil)
    entries.first.end = at(10)
    try desk.desk.context.save()
    try await desk.writeTwice()
    #expect(desk.hours() == ["T-6 60"])
}

@MainActor
@Test func `switched on in each of two folders in turn, one place at a time takes time`() async throws {
    let desk = try CopyDesk()
    _ = try await desk.copyTwo()
    var tasks = [acmeFolder: desk.app.change { $0.tasks }]
    var connected = acmeFolder
    for folder in [otherFolder, acmeFolder, otherFolder, acmeFolder] {
        tasks[connected] = desk.app.change { $0.tasks }
        let next = tasks[folder] ?? desk.app.change { Array($0.tasks.prefix(5)) }
        desk.app.change { $0.tasks = next }
        let account = try desk.connect(folder)
        connected = folder
        try desk.switchOn()
        try await desk.writeTwice()

        #expect(desk.hours() == ["T-6 60"])
        let places = try desk.places()
        #expect(places.count { $0.trackerAccountID == account.id } == 1)
        // The other folder's is kept, and only once.
        #expect(places.count == 2)
    }
}

@MainActor
@Test func `a kept place holds no day back, and other projects' time goes on`() async throws {
    let desk = try CopyDesk()
    _ = try await desk.copyTwo()
    let mobile = Project(name: "Mobile app", workspace: desk.webShop.workspace)
    desk.desk.context.insert(mobile)
    try desk.disconnect()
    try desk.connect()
    try desk.switchOn(mobile)
    let day = 1440.0
    let later = at(40 * day)
    try desk.entry(40 * day - 60, 40 * day - 40, on: nil, of: mobile)
    try desk.roster.lookAgain()
    #expect(try TimeCopyRoster.daysToCopy(with: [], to: desk.places(), now: later, calendar: prague).count == 41)

    try await desk.desk.write(at: later)
    let today = prague.startOfDay(for: later)
    #expect(try desk.places().map(\.waitsSince) == [today, today])
    #expect(try TimeCopyRoster.daysToCopy(with: [], to: desk.places(), now: later, calendar: prague) == [today])
    #expect(desk.app.change { state in state.tasks.flatMap(\.time).map(\.minutes).sorted() } == [20, 60])
}
