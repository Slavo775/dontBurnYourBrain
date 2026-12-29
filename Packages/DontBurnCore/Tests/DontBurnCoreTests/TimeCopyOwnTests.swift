@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #281: once the Tasks app is a project's own tracker, what was copied
// before is found by its own records, on any day, so each minute is there once.

private let otherFolder = "0000000000000002"

/// Web shop on Jira, with 50 and 30 minutes without a task on day 0, nine's
/// day, copied to T-6. One sender writes all the time, as in the app.
@MainActor
private final class OwnDesk {
    let copies: CopyDesk
    let long: TimeEntry
    let short: TimeEntry
    var sender: WorklogSender
    /// The day "Write time by itself" is on since.
    var since = nineDay

    init() async throws {
        copies = try CopyDesk()
        long = try copies.entry(0, 50, on: nil)
        short = try copies.entry(60, 90, on: nil)
        sender = copies.desk.sender()
        try await write(on: 0)
        #expect(hours() == ["T-6 80"])
    }

    var app: StandInTasksApp {
        copies.app
    }

    var context: ModelContext {
        copies.desk.context
    }

    var account: TrackerAccount {
        get throws {
            try #require(context.fetch(FetchDescriptor<TrackerAccount>()).first { $0.kind == .tasksApp })
        }
    }

    /// What the app writes by itself at 19:00 of `day`, after a change of the day 0 or of none.
    func write(on day: Double, isChanged: Bool = false) async throws {
        let now = at(day * 1440 + 600)
        let days = TimeReview.daysToWrite(
            since: .distantPast, changed: isChanged ? [nineDay] : [], now: now, calendar: prague,
        )
        try await sender.write(days, since: since, calendar: prague) { now }
    }

    func disconnect() throws {
        try TrackerAccountRoster(context: context, secrets: InMemorySecrets()).remove(account)
    }

    func connect(_ folder: String = acmeFolder) throws {
        app.change { $0.folder = folder }
        _ = try TrackerAccountRoster(context: context, secrets: InMemorySecrets())
            .connectTasksApp(at: "tasks-app://\(folder)", scopes: [])
    }

    func switchOn(in scope: String = "acme-web", on day: Double) throws {
        try copies.roster.start(copies.webShop, in: scope, of: account, at: at(day * 1440), calendar: prague)
    }

    func track(with account: TrackerAccount?) throws {
        copies.webShop.useTracker(account)
        copies.webShop.trackerScope = account?.kind == .tasksApp ? "acme-web" : nil
        try context.save()
    }

    /// Gives the 50 minutes the task T-1.
    func give() throws {
        try long.link(fitting: TasksAppDesk.footer)
        try context.save()
    }

    /// The minutes on each task that has some, as `T-1 50`.
    func hours() -> [String] {
        app.change { state in
            state.tasks.filter { !$0.time.isEmpty }.map { task in
                "\(task.id) \(task.time.reduce(0) { $0 + $1.minutes })"
            }.sorted()
        }
    }

    func copy() throws -> TimeCopy {
        try #require(context.fetch(FetchDescriptor<TimeCopy>()).first)
    }
}

/// What he did with the copying after the day that was copied.
enum LaterChange: CaseIterable {
    case offAndOn, removedAndOn, otherScope, off
}

@MainActor
@Test(arguments: LaterChange.allCases)
func `an earlier day is there once, whatever became of the copying since`(change: LaterChange) async throws {
    let desk = try await OwnDesk()
    switch change {
    case .offAndOn:
        try desk.copies.roster.stop(desk.copies.webShop)
        try desk.switchOn(on: 1)
    case .removedAndOn:
        try desk.disconnect()
        try desk.connect()
        try desk.switchOn(on: 1)
    case .otherScope:
        try desk.switchOn(in: "globex-api", on: 1)
    case .off:
        try desk.copies.roster.stop(desk.copies.webShop)
    }
    try await desk.write(on: 1)
    #expect(desk.hours() == ["T-6 80"])
    try desk.track(with: desk.account)
    try desk.give()
    for _ in 0 ..< 2 {
        try await desk.write(on: 1, isChanged: true)
        #expect(desk.hours() == ["T-1 50", "T-6 30"])
    }
}

@MainActor
@Test func `copying on and off in other tasks leaves the first ones right`() async throws {
    let desk = try await OwnDesk()
    let mine = desk.app.change { $0.tasks }
    try desk.connect(otherFolder)
    desk.app.change { $0.tasks.removeLast() }
    try desk.switchOn(on: 0)
    try desk.copies.roster.stop(desk.copies.webShop)
    desk.app.change { $0.tasks = mine }
    try desk.connect()
    try desk.track(with: desk.account)
    try desk.give()
    try await desk.write(on: 0)
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
}

@MainActor
@Test(arguments: [false, true])
func `beside another tracker, an earlier day stays as it was copied`(isOnAgain: Bool) async throws {
    let desk = try await OwnDesk()
    try desk.copies.roster.stop(desk.copies.webShop)
    if isOnAgain {
        try desk.switchOn(on: 1)
    }
    desk.long.end = at(10)
    try desk.context.save()
    try await desk.write(on: 1, isChanged: true)
    #expect(desk.hours() == ["T-6 80"])
}

@MainActor
@Test func `time without a task never comes to a copy of the project's own tracker`() async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    try desk.copies.entry(200, 260, on: nil)
    try await desk.write(on: 0)
    try await desk.write(on: 0)
    #expect(desk.hours() == ["T-6 80"])
}

// MARK: - Days no longer looked at by themselves

@MainActor
@Test(arguments: [false, true])
func `on day 40 a shrink without a good answer is right at the next write`(isMade: Bool) async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    try desk.give()
    if isMade {
        desk.app.loseAnswer(to: "editTime")
    } else {
        desk.app.fail("editTime", with: IssueTrackerError.refused)
    }
    try await desk.write(on: 40, isChanged: true)
    #expect(desk.hours() == ["T-1 50", isMade ? "T-6 30" : "T-6 80"])
    try await desk.write(on: 40)
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
    #expect(try desk.copy().failure == nil)
}

@MainActor
@Test(arguments: [false, true])
func `on day 40 what changed while nothing was written gets there, also after a start`(isStart: Bool) async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    try await desk.write(on: 40)
    // Nobody noted this change.
    try desk.give()
    if isStart {
        desk.sender = desk.copies.desk.sender()
    } else {
        try desk.sender.lookAgain()
    }
    try await desk.write(on: 40)
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
}

@MainActor
@Test func `on day 40 an app that was gone gets the change once it is back`() async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    try desk.give()
    desk.app.change { $0.isAllowed = false }
    try await desk.write(on: 40, isChanged: true)
    #expect(desk.hours() == ["T-6 80"])
    desk.app.change { $0.isAllowed = true }
    try await desk.write(on: 40)
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
}

@MainActor
@Test func `a copy he changed by hand is left as it is, and an old one is not asked for again`() async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    desk.app.change { state in
        let place = state.tasks.firstIndex { $0.id == "T-6" }
        state.tasks[place ?? 0].time[0].minutes = 75
    }
    try desk.give()
    try await desk.write(on: 40, isChanged: true)
    #expect(desk.hours() == ["T-1 50", "T-6 75"])
    #expect(try desk.copy().failure == .changedThere)
    let calls = desk.app.operations.count
    try await desk.write(on: 40)
    #expect(desk.app.operations.count == calls)
    #expect(desk.hours() == ["T-1 50", "T-6 75"])
}

// MARK: - When every copy is looked at

/// Each of these has every copied day looked at again.
enum LookAgain: CaseIterable {
    case otherTrackerAndBack, lookAgain
}

@MainActor
@Test(arguments: LookAgain.allCases)
func `every copied day is looked at once, and again after a tracker changed or he asks`(
    reason: LookAgain,
) async throws {
    let desk = try await OwnDesk()
    try desk.track(with: desk.account)
    try await desk.write(on: 40)
    // A change that no save told of, so only a look at every day finds it.
    try desk.give()
    try await desk.write(on: 40)
    #expect(desk.hours() == ["T-6 80"])
    switch reason {
    case .otherTrackerAndBack:
        try desk.track(with: nil)
        try await desk.write(on: 40)
        #expect(desk.hours() == ["T-6 80"])
        try desk.track(with: desk.account)
    case .lookAgain:
        try desk.sender.lookAgain()
    }
    try await desk.write(on: 40)
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
}

@MainActor
@Test func `his Send goes first while every copied day is looked at, and no day is lost`() async throws {
    let desk = try await OwnDesk()
    for day in 1 ..< 6 {
        try desk.copies.entry(Double(day) * 1440, Double(day) * 1440 + 20, on: nil)
    }
    try await desk.write(on: 5)
    #expect(desk.hours() == ["T-6 180"])
    try desk.track(with: desk.account)
    for entry in desk.copies.webShop.entries ?? [] where entry !== desk.short {
        try entry.link(fitting: TasksAppDesk.footer)
    }
    try desk.context.save()

    desk.sender = desk.copies.desk.sender()
    let writing = Task { try await desk.write(on: 60) }
    while desk.sender.work != .writing {
        await Task.yield()
    }
    let calls = desk.app.operations.count
    try await desk.sender.send([]) { sentTime }
    #expect(desk.app.operations.count == calls)
    await #expect(throws: WorklogSenderError.busy) { try await writing.value }
    #expect(desk.hours() == ["T-6 180"])

    try await desk.write(on: 60)
    #expect(desk.hours() == ["T-1 150", "T-6 30"])
}

// MARK: - Before the day he switched the writing on

/// Known limit: such a day waits in Time review for his click, and the copy shrank already.
@MainActor
@Test func `the task of a day before the writing was switched on waits for his Send`() async throws {
    let desk = try await OwnDesk()
    try desk.disconnect()
    try desk.connect()
    // Connected again a day later, it writes from that day on.
    desk.since = prague.startOfDay(for: at(1440))
    try desk.track(with: desk.account)
    try desk.give()
    try await desk.write(on: 1, isChanged: true)
    #expect(desk.hours() == ["T-6 30"])

    let review = try desk.copies.desk.review(now: at(1440 + 600), since: desk.since)
    #expect(review.rows.first { $0.issue?.key == "T-1" }?.waitsForHim == true)
    try await desk.sender.send(desk.sender.prepare(review)) { sentTime }
    #expect(desk.hours() == ["T-1 50", "T-6 30"])
}

// MARK: - Agents' time he accepted

/// The tracker of Data platform after the Tasks app was connected again.
enum NextTracker: CaseIterable {
    case none, jira, own, otherTasks, otherTasksAndBack
}

@MainActor
private extension TasksAppDesk {
    /// Connects the tasks of `folder`, without the ones before when `isNew`.
    func connect(_ folder: String = acmeFolder) throws -> TrackerAccount {
        app.change { $0.folder = folder }
        return try TrackerAccountRoster(context: context, secrets: InMemorySecrets())
            .connectTasksApp(at: "tasks-app://\(folder)", scopes: [])
    }

    func disconnect(_ account: TrackerAccount) throws {
        try TrackerAccountRoster(context: context, secrets: InMemorySecrets()).remove(account)
    }

    /// Every agent minute there.
    func agentMinutes() -> [Int] {
        app.change { state in state.tasks.flatMap(\.time).filter { $0.kind == "agent" }.map(\.minutes) }
    }
}

@MainActor
@Test(arguments: NextTracker.allCases)
func `agents' time that was sent is there once after connecting again`(next: NextTracker) async throws {
    let desk = try TasksAppDesk()
    try desk.accept(25)
    try await desk.write()
    #expect(desk.agentMinutes() == [25])
    try desk.disconnect(desk.account)
    var account = try desk.connect(next == .otherTasks || next == .otherTasksAndBack ? otherFolder : acmeFolder)
    if next == .otherTasksAndBack {
        desk.project.useTracker(account)
        try await desk.write()
        account = try desk.connect()
    }
    switch next {
    case .none, .jira:
        desk.project.useTracker(next == .jira ? desk.desk.webShop.trackerAccount : nil)
        try TimeCopyRoster(context: desk.context).start(
            desk.project, in: "globex-api", of: account, at: nine, calendar: prague,
        )
    case .own, .otherTasks, .otherTasksAndBack:
        desk.project.useTracker(account)
        desk.project.trackerScope = "globex-api"
        try desk.context.save()
    }
    for _ in 0 ..< 2 {
        try await desk.write()
        #expect(desk.agentMinutes() == [25])
    }
}

@MainActor
@Test func `agents' time that was never sent goes once the Tasks app is the own tracker again`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(25)
    try desk.disconnect(desk.account)
    try desk.project.useTracker(desk.connect())
    desk.project.trackerScope = "globex-api"
    try desk.context.save()
    for _ in 0 ..< 2 {
        try await desk.write()
        #expect(desk.agentMinutes() == [25])
    }
}
