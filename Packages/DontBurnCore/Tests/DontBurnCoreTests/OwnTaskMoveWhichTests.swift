@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: which task there an own task is, and which only looks like it.

private let today = "2026-01-15"

private extension MoveDesk {
    /// Puts `tasks` into Data platform's project there, from T-6 on.
    func bring(_ tasks: StandInTask...) {
        app.change { state in
            state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
            for task in tasks {
                var task = task
                (task.id, task.project) = ("T-\(state.tasks.count + 1)", "Data-platform")
                state.tasks.append(task)
            }
        }
    }

    /// The tasks there whose title holds `title`.
    func tasks(_ title: String) -> [StandInTask] {
        app.change { state in state.tasks.filter { $0.title.contains(title) } }
    }
}

/// 25 minutes of the owner's from `start` on, on nine's day.
private func stretch(_ start: String) -> [StandInEntry] {
    [StandInEntry(id: "h1", day: today, start: start, minutes: 25)]
}

@MainActor
@Test(arguments: [nil, false, true])
func `a finished task of the same title and another ticket stays as it is`(isUpdateLost: Bool?) async throws {
    let desk = try MoveDesk()
    desk.bring(StandInTask(
        id: "", title: "Release", status: "done", links: ["GLX-1"], brief: "The first.", solution: "Shipped.",
    ))
    let first = desk.app.change { $0.tasks[5] }
    let second = try desk.add("Release", reference: "GLX-2", note: "The second.", from: 200, minutes: 25)
    if let isUpdateLost {
        // Cut off while the new one gets its title.
        desk.app.change { $0.failures["update"] = (IssueTrackerError.noAnswer, isUpdateLost) }
        #expect(await desk.moveAll().error as? IssueTrackerError == .noAnswer)
    }
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks[5] } == first)
    let releases = desk.tasks("Release")
    #expect(releases.map(\.title) == ["Release", "Release"])
    let made = try #require(releases.last)
    #expect((made.status, made.links, made.brief) == ("doing", ["GLX-2"], "The second."))
    #expect(made.time.map(\.minutes) == [25])
    // Its entries here name it by that title too.
    #expect(try desk.desk.row(made.id).issue?.title == "Release")
    #expect(try second.links(in: desk.desk.context).isEmpty)
}

@MainActor
@Test func `with the hours of a file, a task of the title is the one, whatever its ticket`() async throws {
    let desk = try MoveDesk()
    desk.bring(StandInTask(id: "", title: "Release", status: "done", links: ["GLX-1"], time: stretch("13:20")))
    try desk.add("Release", reference: "GLX-2", note: "The second.", from: 200, minutes: 25)
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let releases = desk.tasks("Release")
    #expect(releases.map(\.status) == ["doing"] && releases.map(\.brief) == ["The second."])
    #expect(releases.first?.time.map(\.minutes) == [25])
}

@MainActor
@Test(arguments: [("done", ""), ("done", "Raised the limit."), ("dropped", "")])
func `the ticket's task that he finished there stays so, and one that a file brought in as done is open again`(
    status: String, solution: String,
) async throws {
    let desk = try MoveDesk()
    desk.bring(StandInTask(
        id: "", title: "Retries", status: status, links: ["GLX-101"], solution: solution, time: stretch("08:00"),
    ))
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let retry = try #require(desk.tasks("Retries").first)
    #expect(retry.status == (status == "done" && solution.isEmpty ? "doing" : status))
    #expect(retry.solution == solution)
    // Its hours of these days go on top all the same.
    #expect(retry.time.map(\.minutes).sorted() == [25, 30, 30, 35])
}

@MainActor
@Test func `a task that another app made is the one once it has the hours, and stays as it is`() async throws {
    let desk = try MoveDesk()
    let title = "Set up the staging database"
    desk.bring(
        StandInTask(
            id: "", title: title, status: "review", brief: "From the plan.", source: "Another app/plan#7",
            time: [StandInEntry(id: "h1", day: "2026-01-12", start: "10:00", minutes: 100)],
        ),
        // Without any of its hours it is that app's alone, whatever its ticket.
        StandInTask(id: "", title: "Retries", links: ["GLX-101"], source: "Another app/plan#8"),
    )
    let theirs = desk.app.change { Array($0.tasks[5 ... 6]) }
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let staging = desk.tasks(title)
    #expect(staging.map(\.status) == ["review"] && staging.map(\.brief) == ["From the plan."])
    #expect(staging.first?.time.map(\.minutes) == [100, 20])
    #expect(desk.tasks("Retries") == [theirs[1]])
    #expect(desk.tasks("Retry the nightly import").map(\.links) == [["GLX-101"]])
    try desk.expectNothingWaits()
}

@MainActor
@Test func `two own tasks of one title and two tickets each get their own task of a file`() async throws {
    let desk = try MoveDesk()
    desk.bring(
        StandInTask(id: "", title: "Release", status: "done", links: ["GLX-1"], time: stretch("13:20")),
        StandInTask(id: "", title: "Release", status: "done", links: ["GLX-2"], time: stretch("14:00")),
    )
    let first = try desk.add("Release", reference: "GLX-1", note: "The first.", from: 200, minutes: 25)
    try OwnTaskRoster(context: desk.desk.context).mark(first, as: .done)
    try desk.add("Release", reference: "GLX-2", note: "The second.", from: 240, minutes: 25)
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let releases = desk.tasks("Release")
    #expect(releases.map(\.status) == ["done", "doing"])
    #expect(releases.map(\.brief) == ["The first.", "The second."])
    #expect(releases.map { $0.time.map(\.minutes) } == [[25], [25]])
}

@MainActor
@Test func `of two own tasks of one ticket the first is his task there, and each note is there once`() async throws {
    let desk = try MoveDesk()
    desk.bring(StandInTask(id: "", title: "Made by hand", links: ["GLX-101"]))
    try desk.add("Look at the retries", reference: "GLX-101", note: "Second thoughts.", from: 200, minutes: 25)
    // A file of hours went into another project.
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "archive", name: "Archive"))
        state.tasks.append(StandInTask(
            id: "T-7", title: "Retries", project: "archive", status: "done", links: ["GLX-101"], time: stretch("13:20"),
        ))
    }
    let move = desk.move()
    await move.count(at: at(600))
    let both = ["Look at the retries", "Retry the nightly import"]
    #expect(move.plan?.elsewhere == both.map { .init(title: $0, scope: "archive") })
    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    let tasks = desk.app.change { state in
        state.tasks.filter { $0.project == "Data-platform" && $0.links == ["GLX-101"] }
    }
    #expect(tasks.map(\.title) == ["Made by hand", "Retry the nightly import"])
    #expect(tasks.map(\.brief) == ["Second thoughts.", "Three tries.\nThen it gives up."])
    #expect(tasks.map { $0.time.map(\.minutes).sorted() } == [[25], [30, 30, 60]])
}

@MainActor
@Test func `another project's own task of the ticket keeps to itself, and its project is named`() async throws {
    let desk = try MoveDesk()
    let other = try OwnTaskRoster(context: desk.desk.context)
        .create(title: "Look at the retries", reference: "GLX-101", note: "", in: desk.desk.desk.sideProject)
    // It moved before, and agents write time on it there.
    let source = "This app/\(other.id.uuidString)"
    desk.app.change { state in
        state.tasks.append(StandInTask(
            id: "T-6", title: "Look at the retries", project: "globex-api", status: "doing", links: ["GLX-101"],
            source: source, time: [StandInEntry(id: "h1", day: today, start: "09:00", minutes: 20, kind: "agent")],
        ))
    }
    let theirs = desk.app.change { $0.tasks[5] }
    let move = desk.move()
    await move.count(at: at(600))
    #expect(move.plan?.elsewhere == [.init(title: "Retry the nightly import", scope: "globex-api")])
    #expect(move.plan?.new == 4 && move.plan?.staying.isEmpty == true)
    move.isPrivate = true
    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks[5] } == theirs)
    let retry = try #require(desk.tasks("Retry the nightly import").first)
    #expect(retry.links == ["GLX-101"] && retry.brief == "Three tries.\nThen it gives up.")
    #expect(retry.time.map(\.minutes).sorted() == [30, 30, 60])
}

@MainActor
@Test func `time that agents write on a moved task draws no second one of the title onto it`() async throws {
    let desk = try MoveDesk()
    await desk.moveAll()
    let title = "Retry the nightly import"
    desk.app.change { state in
        guard let index = state.tasks.firstIndex(where: { $0.title == title }) else { return }
        state.tasks[index].time.append(
            StandInEntry(id: "h9", day: today, start: "20:00", minutes: 10, kind: "agent"),
        )
        state.tasks[index].status = "done"
    }
    let first = try #require(desk.tasks(title).first)
    desk.project.usesOwnTasks = true
    try desk.add(title, note: "For February.", from: 200, minutes: 25)
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let tasks = desk.tasks(title)
    #expect(tasks.first == first)
    #expect(tasks.map(\.status) == ["done", "doing"])
    #expect(tasks.last?.brief == "For February." && tasks.last?.time.map(\.minutes) == [25])
}

@MainActor
@Test func `a file's hours in another project are named for a task without a ticket too`() async throws {
    let desk = try MoveDesk()
    let title = "Set up the staging database"
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "warehouse", name: "Warehouse"))
        state.tasks.append(StandInTask(
            id: "T-6", title: title, project: "warehouse", status: "done",
            time: [StandInEntry(id: "h1", day: "2026-01-12", start: "10:00", minutes: 120)],
        ))
    }
    let move = desk.move()
    await move.count(at: at(600))
    #expect(move.plan?.elsewhere == [.init(title: title, scope: "warehouse")])

    move.scope = "warehouse"
    await move.count(at: at(600))
    #expect(move.plan?.elsewhere.isEmpty == true && move.plan?.known == 1)
}

@MainActor
@Test func `tasks that an earlier move took into another project are named, and stay there`() async throws {
    let desk = try MoveDesk()
    let move = desk.move()
    move.scope = "acme-web"
    await move.count(at: at(600))
    desk.app.fail("logTime")
    await move.move { at(600) }
    #expect(move.error as? WorklogFailure == .unreachable)

    // A new project, another one, and the one they are in.
    for (scope, count) in [(nil, 4), ("globex-api", 4), ("acme-web", 0)] {
        move.scope = scope
        await move.count(at: at(600))
        #expect(move.scope == scope && move.plan?.known == 4)
        #expect(move.plan?.staying.map(\.scope) == Array(repeating: "acme-web", count: count))
    }
}

@MainActor
@Test func `finished there since, a task stays so when he moves again after he added the account anew`() async throws {
    let desk = try MoveDesk()
    await desk.moveAll()
    let title = "Retry the nightly import"
    desk.app.change { state in
        guard let index = state.tasks.firstIndex(where: { $0.title == title }) else { return }
        (state.tasks[index].status, state.tasks[index].solution) = ("done", "Raised the limit.")
    }
    let finished = desk.tasks(title)
    // What this app knew of the move went with the account.
    for record in try desk.desk.context.fetch(FetchDescriptor<MovedOwnTask>()) {
        desk.desk.context.delete(record)
    }
    desk.project.usesOwnTasks = true
    let again = await desk.moveAll()

    #expect(again.outcome == "0 failed, [] wait")
    #expect(desk.tasks(title) == finished)
}
