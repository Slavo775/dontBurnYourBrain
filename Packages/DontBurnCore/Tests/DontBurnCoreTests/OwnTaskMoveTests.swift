@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: a project's own tasks move into the Tasks app with their hours,
// and nothing here changes but whose task the time is on.

private let days = (today: "2026-01-15", before: "2026-01-14", staging: "2026-01-12")

/// What the Tasks app holds after a whole move of the desk's tasks.
private let moved = [
    "Retry the nightly import | doing | GLX-101 | 2026-01-14 10:00 30 owner | 2026-01-15 10:00 30 agent | "
        + "2026-01-15 10:00 60 owner",
    "Set up the staging database | done | 2026-01-12 10:00 120 owner",
    "Tidy the import dashboards | todo",
    "Write up the warehouse schema | doing | https://example.com/tickets/42 | 2026-01-14 12:00 90 owner",
]

@MainActor
@Test func `it counts first and writes nothing, then moves the tasks with their state and their hours`() async throws {
    let desk = try MoveDesk()
    let before = desk.entries()
    let move = desk.move()

    await move.count(at: at(600))

    let plan = try #require(move.plan)
    #expect(plan.new == 4 && plan.known == 0)
    #expect(plan.time.tracked == 300 * 60 && plan.time.fromAI == 30 * 60)
    #expect(plan.days == 3)
    #expect(plan.there.isEmpty && plan.waiting.isEmpty)
    #expect(move.scope == nil && move.canMakeScope)
    #expect(Set(desk.app.operations) == ["projects", "search", "list"])
    #expect(desk.project.trackerAccount == nil)

    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.there() == moved)
    #expect(desk.entries() == before)
    #expect(desk.project.trackerAccount === desk.desk.account)
    #expect(desk.project.trackerScope == "Data-platform")
    #expect(!desk.project.usesOwnTasks)
    // They stay in the store, and nothing of the project names one.
    #expect(desk.project.ownTasks?.count == 4)
    #expect(try desk.desk.context.fetch(FetchDescriptor<IssueLink>()).allSatisfy { $0.trackerKind == .tasksApp })
    try desk.expectNothingWaits()
}

@MainActor
@Test func `a task's texts and days go with it, and a reference that is no link leads its text`() async throws {
    let desk = try MoveDesk()
    await desk.moveAll()

    let tasks = desk.app.change { Dictionary(uniqueKeysWithValues: $0.tasks.map { ($0.title, $0) }) }
    let retry = try #require(tasks["Retry the nightly import"])
    #expect(retry.brief == "Three tries.\nThen it gives up.")
    #expect(retry.began == days.before && retry.ended == days.today)
    let staging = try #require(tasks["Set up the staging database"])
    #expect(staging.brief == "see the wiki\n\nTwo sizes up." && staging.links.isEmpty)
    #expect(staging.began == days.staging && staging.ended == days.staging)
    let dashboards = try #require(tasks["Tidy the import dashboards"])
    #expect(dashboards.began == nil && dashboards.brief.isEmpty)
    // Its block, planned for tomorrow, is on it there.
    let planned = try desk.desk.context.fetch(FetchDescriptor<TimeBlock>()).first { $0.state == .planned }
    #expect(planned?.issueLink?.key == dashboards.id)
}

@MainActor
@Test func `a second move finds nothing to do, and time of an own task since then goes on top`() async throws {
    let desk = try MoveDesk()
    await desk.moveAll()
    desk.project.usesOwnTasks = true

    let again = desk.move()
    await again.count(at: at(600))
    let plan = try #require(again.plan)
    #expect(plan.new == 0 && plan.known == 4)
    #expect(plan.time.total == 0 && plan.days == 0 && plan.there.isEmpty)
    await again.move { at(600) }
    #expect(again.outcome == "0 failed, [] wait")
    #expect(desk.there() == moved)

    // Counted in the whole minutes of each entry, as everywhere: 20 and 10, not 31 together.
    desk.project.usesOwnTasks = true
    try desk.desk.entry(90, 110.5, on: desk.retry.issue)
    try desk.desk.entry(115, 125.5, on: desk.retry.issue)
    try desk.desk.accept(15, on: desk.retry.id.uuidString, from: 20)
    let third = desk.move()
    await third.count(at: at(600))
    #expect(third.plan?.time.tracked == 30 * 60 && third.plan?.time.fromAI == 15 * 60 && third.plan?.days == 1)
    await third.move { at(600) }
    #expect(third.outcome == "0 failed, [] wait")
    #expect(desk.there()[0] == "Retry the nightly import | doing | GLX-101 | 2026-01-14 10:00 30 owner | "
        + "2026-01-15 10:00 45 agent | 2026-01-15 10:00 90 owner")
    try desk.expectNothingWaits()
}

// MARK: - Where they go

@MainActor
@Test func `a new project there is private when he says so, and one that is there is taken as it is`() async throws {
    let desk = try MoveDesk()
    let move = desk.move()
    await move.count(at: at(600))
    move.isPrivate = true
    await move.move { at(600) }
    #expect(desk.app.change { $0.projects.last } == StandInProject(
        slug: "Data-platform", name: "Data platform", isPrivate: true,
    ))

    let other = try MoveDesk()
    other.app.change { $0.projects.append(StandInProject(slug: "data", name: "data platform")) }
    let known = other.move()
    await known.count(at: at(600))
    #expect(known.scope == "data" && !known.canMakeScope)
    await known.move { at(600) }
    #expect(!other.app.operations.contains("addProject"))
    #expect(other.project.trackerScope == "data")

    // Or into any other he chooses.
    let third = try MoveDesk()
    let chosen = third.move()
    await chosen.count(at: at(600))
    chosen.scope = "globex-api"
    await chosen.count(at: at(600))
    #expect(chosen.scope == "globex-api")
    await chosen.move { at(600) }
    #expect(third.app.change { $0.tasks.filter { $0.project == "globex-api" }.count } == 5)
}

// MARK: - What is there already

@MainActor
@Test func `hours that came there with a file go no second time, and their days are named`() async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    let had = desk.app.change { state in state.tasks.suffix(2).map(\.time) }
    let move = desk.move()
    await move.count(at: at(600))

    let plan = try #require(move.plan)
    #expect(move.scope == "Data-platform")
    #expect(plan.new == 2 && plan.known == 2)
    #expect(plan.time.tracked == 90 * 60 && plan.time.fromAI == 0 && plan.days == 1)
    #expect(plan.there == [
        .init(id: desk.retry.id, title: desk.retry.title, days: [prague.startOfDay(for: at(-1440)), nineDay]),
        .init(id: desk.staging.id, title: desk.staging.title, days: [prague.startOfDay(for: at(-4320))]),
    ])

    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { state in state.tasks[5 ... 6].map(\.time) } == had)
    #expect(desk.app.change { state in state.tasks.filter { $0.project == "Data-platform" }.count } == 4)
    #expect(try desk.desk.row("T-6").worklogState == .sent)
    // They get what the file did not know: that one is still open, and their texts.
    let taken = desk.app.change { state in state.tasks[5 ... 6].map { [$0.title, $0.status, $0.brief] } }
    #expect(taken == [
        ["Nightly retries", "doing", "Three tries.\nThen it gives up."],
        ["Set up the staging database", "done", "see the wiki\n\nTwo sizes up."],
    ])
    try desk.expectNothingWaits()

    // Asked again, the same days are named, and nothing goes.
    desk.project.usesOwnTasks = true
    let again = desk.move()
    await again.count(at: at(600))
    #expect(again.plan?.there == plan.there)
    #expect(again.plan?.time.total == 0)
}

@MainActor
@Test(arguments: [false, true])
func `of a day with some time there, what is missing of each kind goes`(isAgentsThere: Bool) async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
        state.tasks.append(StandInTask(
            id: "T-6", title: "Retry the nightly import", project: "Data-platform", status: "done",
            time: [StandInEntry(
                id: "h7", day: days.today, start: "10:00", minutes: 25, kind: isAgentsThere ? "agent" : "owner",
            )],
        ))
    }
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    // Of the kind that is there goes what was missing, 35 of his 60 or 5 of the agents' 30.
    #expect(desk.app.hours("T-6").sorted() == [
        "h7 \(days.today) 10:00 25 \(isAgentsThere ? "agent" : "owner")",
        "h8 \(days.before) 10:00 30 owner",
        "h9 \(days.today) 10:00 \(isAgentsThere ? 60 : 35) owner Read the log",
        "h10 \(days.today) 10:00 \(isAgentsThere ? 5 : 30) agent",
    ].sorted())
    try desk.expectNothingWaits()
}

// MARK: - What waits

@MainActor
@Test func `a task whose block runs waits, and moves once the block ended`() async throws {
    let desk = try MoveDesk()
    let engine = TimerEngine(context: desk.desk.context)
    try engine.start(desk.globex, minutes: 60, project: desk.project, issue: desk.retry.issue, at: at(200))

    let move = desk.move()
    await move.count(at: at(210))
    #expect(move.plan?.waiting == ["Retry the nightly import"])
    #expect(move.plan?.new == 3)
    await move.move { at(210) }
    #expect(move.outcome == #"0 failed, ["Retry the nightly import"] wait"#)
    #expect(desk.project.usesOwnTasks)
    #expect(try engine.runningBlock()?.issueLink?.trackerKind == .ownTasks)
    #expect(desk.there().count == 3)

    try engine.end(at: at(220))
    let rest = await desk.moveAll()
    #expect(rest.outcome == "0 failed, [] wait")
    #expect(!desk.project.usesOwnTasks)
    #expect(desk.there()[0].hasSuffix("2026-01-15 10:00 80 owner"))
}

@MainActor
@Test func `it waits for a send, and nothing is written by itself under it`() async throws {
    let desk = try MoveDesk()
    let sender = desk.desk.sender()
    let move = OwnTaskMove(
        of: desk.project, into: desk.desk.account, sender: sender, calendar: prague, writesSince: nil,
    ) { try desk.app.tracker() }
    await move.count(at: at(600))
    sender.isAsking = true
    await move.move { at(600) }
    #expect(move.error as? WorklogSenderError == .busy)
    #expect(desk.there().isEmpty)

    sender.isAsking = false
    try sender.start(.moving)
    await #expect(throws: WorklogSenderError.busy) {
        try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    }
}

// MARK: - Projects

@MainActor
@Test func `of a project whose time is not tracked the tasks go without hours`() async throws {
    let desk = try MoveDesk()
    desk.project.isTimeTracked = false
    let move = desk.move()
    await move.count(at: at(600))
    #expect(move.plan?.time.total == 0 && move.plan?.new == 4)
    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks.allSatisfy(\.time.isEmpty) })
}

@MainActor
@Test func `an entry of another project keeps its task and holds nothing up`() async throws {
    let desk = try MoveDesk()
    let shop = desk.desk.desk.webShop
    shop.usesOwnTasks = true
    let other = try insert(desk.desk.context, desk.desk.desk.acme, at(300), at(330), project: shop)
    try other.link(fitting: desk.retry.issue)
    try desk.desk.context.save()

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    #expect(!desk.project.usesOwnTasks)
    #expect(other.issueLink?.trackerKind == .ownTasks)
}

// MARK: - The sample

@MainActor
@Test func `the sample's tracker takes a task once, done or open`() async throws {
    let tracker = SampleData.tracker(for: .tasksApp)
    let task = MovedTask(id: UUID(), title: "Tidy", reference: "", note: "", isDone: true, days: [])
    #expect(try await tracker.places(of: task).isEmpty)
    let scope = try await tracker.makeScope(named: "Data platform", isPrivate: false)
    let taken = try await tracker.take(task, into: scope.id, as: nil)
    #expect(try await tracker.take(task, into: scope.id, as: nil) == taken)
    #expect(try await tracker.places(of: task) == [taken])
    #expect(try await tracker.time(on: taken.issue.key).isEmpty)
    #expect(try await !tracker.myIssues().contains(taken.issue))

    let jira = SampleIssueTracker()
    await #expect(throws: IssueTrackerError.unsupported(.takeTasks)) { try await jira.take(task, into: "ACM", as: nil) }
    await #expect(throws: IssueTrackerError.unsupported(.takeTasks)) { try await jira.places(of: task) }
    await #expect(throws: IssueTrackerError.unsupported(.takeTasks)) { try await jira.time(on: "ACM-412") }
    await #expect(throws: IssueTrackerError.unsupported(.takeTasks)) {
        try await jira.makeScope(named: "Acme", isPrivate: true)
    }
}
