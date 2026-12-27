@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: what came there from elsewhere, and what only looks like it.
// Time whose add got no answer is this app's own, and time that he removed
// there is gone.

private let today = "2026-01-15"

private extension MoveDesk {
    /// Puts the ticket's task into Data platform's project there, with no time.
    func bringTicket() {
        app.change { state in
            state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
            state.tasks.append(StandInTask(
                id: "T-6", title: "Retries", project: "Data-platform", status: "doing", links: ["GLX-101"],
            ))
        }
    }

    /// The ticket's task there, as an entry names it.
    static let ticket = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Retries")
}

// MARK: - An add that got no answer

@MainActor
@Test(arguments: [false, true])
func `time sent before the move goes once, also when its answer was lost`(isAnotherProjects: Bool) async throws {
    let desk = try MoveDesk()
    desk.bringTicket()
    // The project works with the Tasks app beside its own tasks, or another project does.
    if isAnotherProjects {
        let export = try desk.desk.project(before: desk.project)
        try insert(desk.desk.context, desk.globex, at(300), at(340), project: export).link(fitting: MoveDesk.ticket)
    } else {
        desk.project.useTracker(desk.desk.account)
        desk.project.trackerScope = "Data-platform"
        try desk.desk.entry(300, 340, on: MoveDesk.ticket)
    }
    try desk.desk.context.save()
    desk.app.loseAnswer(to: "logTime")
    try await desk.desk.sendDay()
    #expect(desk.minutesToday() == ["T-6": 40])

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.minutesToday() == ["T-6": 100])
    try desk.expectNothingWaits()
}

@MainActor
@Test func `time he adds to a day whose add got no answer goes with the next move`() async throws {
    let desk = try MoveDesk()
    // The fourth add is the ticket's of today.
    let cut = desk.move(through: LosingTasksApp(desk.app, call: 4, of: "logTime"))
    await cut.count(at: at(600))
    await cut.move { at(600) }
    #expect(cut.error as? WorklogFailure == .noAnswer)
    let retry = try #require(desk.minutesToday().first { $0.value == 60 }?.key)
    try desk.desk.entry(300, 330, on: DontBurnCore.Issue(trackerKind: .tasksApp, key: retry, title: ""))

    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.minutesToday()[retry] == 90)
    try desk.expectNothingWaits()
}

@MainActor
@Test func `it takes nothing before it knows what became of such an add`() async throws {
    let desk = try MoveDesk()
    let export = try desk.desk.project(before: desk.project)
    try insert(desk.desk.context, desk.globex, at(300), at(340), project: export)
        .link(fitting: TasksAppDesk.nightlyImport)
    try desk.desk.context.save()
    desk.app.loseAnswer(to: "logTime")
    try await desk.desk.sendDay()

    let move = desk.move()
    await move.count(at: at(600))
    desk.app.fail("get")
    await move.move { at(600) }
    #expect(move.error as? WorklogFailure == .unreachable)
    #expect(desk.app.change { $0.tasks.count } == 5)

    // That task's file alone can't be read, which is no reason to keep the others.
    await move.count(at: at(600))
    desk.app.fail("get", with: TasksAppError.broken)
    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks.count } == 9)
}

// MARK: - Time from a file that he removed there

@MainActor
@Test(arguments: [false, true])
func `time he works on a task goes, after he removed the file's there and gave its entries away`(
    byItself: Bool,
) async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    await desk.moveAll()
    let send = { () async throws in
        if byItself {
            try await desk.desk.write()
        } else {
            try await desk.desk.sendDay()
        }
    }
    let file = try desk.desk.row("T-6")
    let (entries, task) = try (file.entries, #require(file.issue))
    // As the app says: he removes it there, and changes the entries' issue in History.
    desk.app.change { $0.tasks[5].time.removeAll { $0.day == today && $0.kind == "owner" } }
    try entries.forEach { try $0.link(fitting: TasksAppDesk.footer) }
    try desk.desk.context.save()
    try await send()
    #expect(desk.minutesToday() == ["T-1": 60])

    // Later that day he is on the first task again, for just as long.
    try desk.desk.entry(300, 360, on: task)
    try await send()
    #expect(desk.minutesToday() == ["T-1": 60, "T-6": 60])

    // Given back, they go to it as time of its own. What he sent himself to the other task he removes himself.
    try entries.forEach { try $0.link(fitting: task) }
    try desk.desk.context.save()
    try await send()
    #expect(desk.minutesToday()["T-6"] == 120)
    #expect(desk.minutesToday()["T-1"] == (byItself ? nil : 60))
}

@MainActor
@Test func `what he removed there before he works on is asked for once the app answers`() async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    await desk.moveAll()
    let file = try desk.desk.row("T-6")
    let (entries, task) = try (file.entries, #require(file.issue))
    // First here, and written, and only then there.
    try entries.forEach { try $0.link(fitting: TasksAppDesk.footer) }
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-1": 60, "T-6": 60])
    desk.app.change { $0.tasks[5].time.removeAll { $0.id == "h2" } }

    try desk.desk.entry(300, 340, on: task)
    desk.app.fail("get")
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-1": 60, "T-6": 15])
    #expect(try desk.desk.row("T-6").worklogState == .sent)

    // Of the file 15 minutes are left there, so 25 of these go.
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-1": 60, "T-6": 40])
}
