@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: copies of a project's time once its own tasks move into the
// Tasks app, or its own tracker becomes that app. Each hour stays there once.

private let dayBefore = nineDay.addingTimeInterval(-86400)

private extension MoveDesk {
    /// Has the time of the project also go to `scope` from the day before nine's on, and writes it.
    func copyFromTheDayBefore(to scope: String) async throws {
        try TimeCopyRoster(context: desk.context).start(
            project, in: scope, of: desk.account, at: at(-1440), calendar: prague,
        )
        try await desk.write(since: dayBefore, changed: [dayBefore])
    }

    /// All minutes there, whoever's.
    func minutesThere() -> Int {
        app.change { state in
            let time = state.tasks.flatMap(\.time)
            return time.reduce(0) { $0 + $1.minutes }
        }
    }

    /// How many records of copies are left.
    func copiesLeft() throws -> Int {
        try desk.context.fetchCount(FetchDescriptor<TimeCopy>())
    }
}

@MainActor
@Test func `own tasks whose time was copied move with it, and it goes on in the same entries`() async throws {
    let desk = try MoveDesk()
    desk.app.change { $0.projects.append(StandInProject(slug: "platform", name: "Platform")) }
    try await desk.copyFromTheDayBefore(to: "platform")
    #expect(desk.there(in: "platform").count == 2)
    let had = desk.app.hours("T-6")
    #expect(!had.isEmpty)

    let move = desk.move(since: dayBefore)
    await move.count(at: at(600))
    // Where the time goes already is where the tasks go too, unless he says otherwise.
    #expect(move.scope == "platform")
    #expect(move.plan?.known == 2 && move.plan?.new == 2)
    #expect(move.plan?.there.isEmpty == true)
    // Only the days before he switched the copies on are left.
    #expect(move.plan?.time.tracked == 120 * 60 && move.plan?.time.fromAI == 0)
    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.hours("T-6") == had)
    #expect(try desk.copiesLeft() == 0)
    try desk.expectNothingWaits()
    // It has the text and the state that time alone did not bring.
    let whole = try MoveDesk()
    await whole.moveAll()
    #expect(desk.there(in: "platform") == whole.there())

    let task = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "")
    let before = desk.minutesToday()["T-6"] ?? 0
    try desk.desk.entry(200, 220, on: task)
    try await desk.desk.write(since: dayBefore)
    #expect(desk.minutesToday()["T-6"] == before + 20)
    let entries = desk.app.change { $0.tasks[5].time }
    #expect(entries.filter { $0.day == "2026-01-15" && $0.kind == "owner" }.count == 1)
}

@MainActor
@Test(arguments: [false, true])
func `renamed or gone to another project there since, no hour of it is there twice`(isChangedThere: Bool) async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "platform", name: "Platform"))
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
    }
    try await desk.copyFromTheDayBefore(to: "platform")
    // From nine's day on it goes elsewhere, and the task has another title here.
    try TimeCopyRoster(context: desk.desk.context).start(
        desk.project, in: "Data-platform", of: desk.desk.account, at: nine, calendar: prague,
    )
    let task = try #require(desk.project.ownTasks?.first { $0.title == "Retry the nightly import" })
    try OwnTaskRoster(context: desk.desk.context).edit(task, title: "Nightly retries", reference: "", note: "")
    try await desk.desk.write(since: dayBefore)
    if isChangedThere {
        desk.app.change { state in
            let place = state.tasks.firstIndex { $0.project == "platform" && !$0.time.isEmpty }
            state.tasks[place ?? 0].time[0].minutes += 5
        }
    }

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    let whole = try MoveDesk()
    await whole.moveAll()
    #expect(desk.minutesThere() == whole.minutesThere() + (isChangedThere ? 5 : 0))
    // What he changed there stays where it is, and the rest is with its task.
    let left = desk.app.change { state in state.tasks.filter { $0.project == "platform" } }
    #expect(left.flatMap(\.time).count == (isChangedThere ? 1 : 0))
    #expect(try desk.copiesLeft() == 0)
    try desk.expectNothingWaits()
}

@MainActor
@Test func `an app that is gone while copies are taken back stops the move, and it goes on later`() async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "platform", name: "Platform"))
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
    }
    try await desk.copyFromTheDayBefore(to: "platform")
    try TimeCopyRoster(context: desk.desk.context).start(
        desk.project, in: "Data-platform", of: desk.desk.account, at: nine, calendar: prague,
    )
    try await desk.desk.write(since: dayBefore)
    let move = desk.move()
    await move.count(at: at(600))
    desk.app.loseAnswer(to: "editTime")
    await move.move { at(600) }
    #expect(move.error as? WorklogFailure == .noAnswer)

    let again = await desk.moveAll()
    #expect(again.outcome == "0 failed, [] wait")
    let whole = try MoveDesk()
    await whole.moveAll()
    #expect(desk.minutesThere() == whole.minutesThere())
    #expect(try desk.copiesLeft() == 0)
}

@MainActor
@Test(arguments: [false, true], ["platform", "Data-platform"])
func `an add whose answer was lost just before the move costs no hour and doubles none`(
    isMade: Bool, scope: String,
) async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "platform", name: "Platform"))
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
    }
    try await desk.copyFromTheDayBefore(to: "platform")
    try desk.desk.entry(300, 330, on: desk.schema.issue)
    if isMade {
        desk.app.loseAnswer(to: "logTime")
    } else {
        desk.app.fail("logTime", with: IssueTrackerError.noAnswer)
    }
    try await desk.desk.write(since: dayBefore)
    #expect(try desk.desk.context.fetch(FetchDescriptor<TimeCopy>()).contains { $0.isOutcomeUnknown })

    let move = desk.move()
    move.scope = scope
    await move.count(at: at(600))
    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
    let whole = try MoveDesk()
    await whole.moveAll()
    #expect(desk.minutesThere() == whole.minutesThere() + 30)
    #expect(try desk.copiesLeft() == 0)
    try desk.expectNothingWaits()
}

@MainActor
@Test func `the task that had the time stays in its project when the tasks go to another one`() async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "platform", name: "Platform"))
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
        // He made it by hand, with time of his own on it.
        state.tasks.append(StandInTask(
            id: "T-6", title: "Retries of the import", project: "platform", links: ["GLX-101"], brief: "His own.",
            time: [StandInEntry(id: "h1", day: "2026-01-02", start: "09:00", minutes: 15)],
        ))
    }
    let made = desk.app.change { $0.tasks[5] }
    try await desk.copyFromTheDayBefore(to: "platform")
    #expect(desk.app.hours("T-6").count > 1)

    let move = desk.move()
    move.scope = "Data-platform"
    await move.count(at: at(600))
    // Its time of these days is this app's own, so it is no reason to choose that project.
    #expect(move.plan?.elsewhere.isEmpty == true)
    #expect(move.plan?.new == 4 && move.plan?.time.tracked == 300 * 60)
    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks[5] } == made)
    let whole = try MoveDesk()
    await whole.moveAll()
    #expect(desk.there() == whole.there())
    #expect(try desk.copiesLeft() == 0)
}

@MainActor
@Test func `an own task whose time is on another app's task there is that one, which stays as it is`() async throws {
    let desk = try MoveDesk()
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "platform", name: "Platform"))
        state.tasks.append(StandInTask(
            id: "T-6", title: "Retries of the import", project: "platform", status: "review", links: ["GLX-101"],
            brief: "From the plan.", source: "Another app/plan#7",
        ))
    }
    try await desk.copyFromTheDayBefore(to: "platform")
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let theirs = desk.app.change { $0.tasks[5] }
    #expect((theirs.status, theirs.brief) == ("review", "From the plan."))
    #expect(theirs.time.map(\.minutes).sorted() == [30, 30, 60])
    #expect(desk.app.change { state in !state.tasks.contains { $0.title == "Retry the nightly import" } })
    #expect(try desk.copiesLeft() == 0)
    try desk.expectNothingWaits()
}

@MainActor
@Test func `two own tasks whose time is on one task there are that one, open while one of them is`() async throws {
    let desk = try MoveDesk()
    desk.app.change { $0.projects.append(StandInProject(slug: "platform", name: "Platform")) }
    let twin = try desk.add("Retry the nightly import", note: "Second thoughts.", from: 200, minutes: 25)
    try OwnTaskRoster(context: desk.desk.context).mark(twin, as: .done)
    // Without a ticket each goes by its title.
    try OwnTaskRoster(context: desk.desk.context).edit(
        desk.retry, title: "Retry the nightly import", reference: "", note: "Three tries.",
    )
    try await desk.copyFromTheDayBefore(to: "platform")
    let title = "Retry the nightly import"
    #expect(desk.app.change { state in state.tasks.count { $0.title == title } } == 1)

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    let tasks = desk.app.change { state in state.tasks.filter { $0.title == title } }
    #expect(tasks.count == 1 && tasks.first?.status == "doing")
    #expect(tasks.first?.brief.contains("Three tries.") == true)
    #expect(tasks.first?.brief.contains("Second thoughts.") == true)
    #expect(desk.minutesToday()[tasks.first?.id ?? ""] == 85)
    try desk.expectNothingWaits()
}

@MainActor
@Test(arguments: [false, true])
func `of two own tasks on one task there, what changed just before the move is there once`(
    isLost: Bool,
) async throws {
    let desk = try MoveDesk()
    desk.app.change { $0.projects.append(StandInProject(slug: "platform", name: "Platform")) }
    let twin = try desk.add("Tidy the import dashboards", from: 200, minutes: 25)
    try TimeCopyRoster(context: desk.desk.context).start(
        desk.project, in: "platform", of: desk.desk.account, at: nine, calendar: prague,
    )
    if isLost {
        // After his time and the agents' on the ticket, the app has the twin's, and only its answer is missing.
        let program = LosingTasksApp(desk.app, call: 3, of: "logTime")
        try await desk.desk.sender(through: program).write([nineDay], since: nineDay, calendar: prague) { at(600) }
        try desk.desk.entry(300, 320, on: desk.dashboards.issue)
    } else {
        // Both are there, and then the twin's time is gone here.
        try desk.desk.entry(300, 320, on: desk.dashboards.issue)
        try await desk.desk.write()
        for entry in desk.project.entries ?? [] where entry.issueLink?.key == twin.id.uuidString {
            desk.desk.context.delete(entry)
        }
    }
    try desk.desk.context.save()
    let title = "Tidy the import dashboards"
    let id = try #require(desk.app.change { state in state.tasks.first { $0.title == title }?.id })

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    // In the first case the time of the other one never was there, so that is a task of its own.
    #expect(desk.minutesToday()[id] == (isLost ? 25 : 20))
    let all = desk.app.change { state in state.tasks.filter { $0.title == title }.flatMap(\.time).map(\.minutes) }
    #expect(all.sorted() == (isLost ? [20, 25] : [20]))
    #expect(try desk.copiesLeft() == 0)
    try desk.expectNothingWaits()
}

@MainActor
@Test func `once the project works with that app itself, a copy only goes when its time gets a task`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: nil)
    try await desk.desk.write()
    #expect(desk.made() == ["Time without a task, 15 10:00 30"])

    desk.webShop.useTracker(desk.desk.account)
    desk.webShop.trackerScope = "acme-web"
    try desk.entry(60, 80, on: nil)
    try await desk.desk.write()
    // No more goes there without a task, and what is there stays.
    #expect(desk.made() == ["Time without a task, 15 10:00 30"])

    try entry.link(fitting: TasksAppDesk.footer)
    try desk.desk.context.delete(#require(desk.webShop.entries?.first { $0.start == at(60) }))
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").isEmpty)
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
}
