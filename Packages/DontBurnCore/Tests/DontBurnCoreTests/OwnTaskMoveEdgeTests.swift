@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: what a move meets there. Tasks that a file of hours made one,
// time that goes on after the move, a project that is not private, tasks he
// deleted there, and a link that is refused.

private let today = "2026-01-15"

extension MoveDesk {
    /// Another own task, with `minutes` of nine's day from `start` minutes after nine on it.
    @discardableResult
    func add(
        _ title: String, reference: String? = nil, note: String = "", from start: Double, minutes: Double,
    ) throws -> OwnTask {
        let task = try OwnTaskRoster(context: desk.context)
            .create(title: title, reference: reference ?? "", note: note, in: project)
        try desk.entry(start, start + minutes, on: task.issue)
        return task
    }

    /// The minutes of the owner there on nine's day, by task.
    func minutesToday() -> [String: Int] {
        app.change { state in
            Dictionary(uniqueKeysWithValues: state.tasks.map { task in
                (task.id, task.time.filter { $0.day == today && $0.kind == "owner" }.reduce(0) { $0 + $1.minutes })
            }.filter { $0.1 > 0 })
        }
    }
}

// MARK: - Two own tasks that are one there

@MainActor
@Test(arguments: ["ticket", "title"])
func `two own tasks that a file made one task there are that one, and no hour is there twice`(
    same: String,
) async throws {
    let desk = try MoveDesk()
    // The desk's file, with the 25 minutes of this one in it too.
    let other = try desk.add(
        same == "title" ? "Set up the staging database" : "Look at the retries",
        reference: same == "ticket" ? "GLX-101" : nil, note: "Second thoughts.", from: 200, minutes: 25,
    )
    desk.bringFileOfHours()
    let place = same == "ticket" ? 5 : 6
    desk.app.change {
        $0.tasks[place].time.append(StandInEntry(id: "h9", day: today, start: "13:20", minutes: 25))
    }
    let before = desk.app.change { $0.tasks[place].time }
    let move = desk.move()
    await move.count(at: at(600))
    let plan = try #require(move.plan)
    #expect(plan.known == 3 && plan.new == 2)
    #expect(plan.time.tracked == 90 * 60)
    let named = same == "ticket" ? "Look at the retries, Retry the nightly import" : "Set up the staging database"
    let titles = plan.there.map(\.title)
    #expect(titles.contains(named))

    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    let task = desk.app.change { $0.tasks[place] }
    #expect(task.time == before)
    // Open while one of them is, with the notes of both.
    #expect(task.status == "doing")
    #expect(task.brief.contains("Second thoughts.") && task.brief.count > "Second thoughts.".count)
    #expect(try other.links(in: desk.desk.context).isEmpty)
    #expect(desk.app.change { $0.tasks.count } == 9)
    try desk.expectNothingWaits()

    // Moved again, all of it is found, and nothing goes.
    desk.project.usesOwnTasks = true
    let again = desk.move()
    await again.count(at: at(600))
    #expect(again.plan?.time.total == 0 && again.plan?.new == 0)
    await again.move { at(600) }
    #expect(desk.app.change { $0.tasks[place].time } == before)
}

@MainActor
@Test func `two own tasks of one title and no file are two tasks there`() async throws {
    let desk = try MoveDesk()
    try desk.add("Retry the nightly import", from: 200, minutes: 25)
    let move = await desk.moveAll()
    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.there().filter { $0.hasPrefix("Retry the nightly import | doing") }.count == 2)
    #expect(desk.minutesToday().values.sorted() == [25, 60])
}

// MARK: - After the move

@MainActor
@Test func `what he works on a day that was there already goes on top, and the day never goes again`() async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    await desk.moveAll()
    #expect(desk.minutesToday() == ["T-6": 60])
    let task = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Nightly retries")

    try desk.desk.entry(300, 320, on: task)
    #expect(try desk.desk.row("T-6").worklogState == .toSend)
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 80])
    #expect(try desk.desk.row("T-6").worklogState == .sent)

    // Time of another task given to this one: the rows become one, and only that time goes.
    try desk.desk.entry(330, 340, on: TasksAppDesk.footer)
    try await desk.desk.write()
    try desk.desk.row("T-1", since: nineDay).relink(to: task, in: desk.desk.context, at: at(600))
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 90])

    // Taken away again down to what came with the file, which stays as it is.
    for entry in try desk.desk.context.fetch(FetchDescriptor<TimeEntry>()) where entry.start >= at(300) {
        desk.desk.context.delete(entry)
    }
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 60])
    #expect(try desk.desk.row("T-6").worklogState == .sent)
}

@MainActor
@Test(arguments: [false, true])
func `time as long as a stretch that came with the file is not taken for it`(isAnswerLost: Bool) async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    await desk.moveAll()
    // The day starts at ten, and the file has 45 minutes from ten on.
    let task = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-6", title: "Nightly retries")
    let entry = try desk.desk.entry(300, 345, on: task)
    if isAnswerLost {
        desk.app.loseAnswer(to: "logTime")
        try await desk.desk.write()
    }
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 105])
    #expect(desk.app.hours("T-6").contains("h5 2026-01-15 10:01 45 owner Read the log"))

    desk.desk.context.delete(entry)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 60])
}

// MARK: - The project there

@MainActor
@Test func `an open project of that name is not taken for the private one he asked for`() async throws {
    let desk = try MoveDesk()
    let move = desk.move()
    await move.count(at: at(600))
    move.isPrivate = true
    // Made there in the meantime, with other marks between the words.
    desk.app.change { $0.projects.append(StandInProject(slug: "dataplatform", name: "DATA/Platform")) }
    await move.move { at(600) }

    #expect(move.error as? IssueTrackerError == .scopeNotPrivate)
    #expect(desk.app.change { $0.tasks.count } == 5)
    #expect(desk.project.trackerAccount == nil)

    // Counted again, it is the one that is offered, as what it is.
    await move.count(at: at(600))
    #expect(move.scope == "dataplatform" && !move.canMakeScope)
}

@MainActor
@Test func `the new project of a move that stopped can still be seen and chosen`() async throws {
    let desk = try MoveDesk()
    let move = desk.move()
    await move.count(at: at(600))
    desk.app.fail("create")
    await move.move { at(600) }
    #expect(move.error as? IssueTrackerError == .unreachable)
    let shown = move.scopes.map(\.id)
    #expect(try shown.contains(#require(move.scope)))

    await move.count(at: at(600))
    #expect(move.scope == "Data-platform" && !move.canMakeScope)
    await move.move { at(600) }
    #expect(move.outcome == "0 failed, [] wait")
}

// MARK: - What he deleted there

@MainActor
@Test func `tasks he deleted there after a move that was cut off get their hours when he moves again`() async throws {
    let whole = try MoveDesk()
    await whole.moveAll()

    let desk = try MoveDesk()
    let cut = desk.move()
    await cut.count(at: at(600))
    desk.app.change { $0.failures["logTime"] = (IssueTrackerError.unreachable, false) }
    await cut.move { at(600) }
    #expect(cut.error != nil)
    #expect(desk.there().count == 4)
    desk.app.change { $0.tasks.removeAll { $0.project == "Data-platform" } }

    let again = desk.move()
    await again.count(at: at(600))
    #expect(again.plan?.new == 4 && again.plan?.time.tracked == 300 * 60)
    await again.move { at(600) }

    #expect(again.outcome == "0 failed, [] wait")
    #expect(desk.there() == whole.there())
    try desk.expectNothingWaits()
}

@MainActor
@Test func `deleted there, a task that two own tasks were is one again, with the hours of both`() async throws {
    let desk = try MoveDesk()
    try desk.add("Look at the retries", reference: "GLX-101", from: 200, minutes: 25)
    desk.bringFileOfHours()
    await desk.moveAll()
    // Of nine's day the 60 minutes of the file, and the 25 that were not in it.
    #expect(desk.minutesToday() == ["T-6": 85])
    desk.app.change { $0.tasks.removeAll { $0.id == "T-6" } }
    desk.project.usesOwnTasks = true

    let again = desk.move()
    await again.count(at: at(600))
    let plan = try #require(again.plan)
    #expect(plan.new == 1 && plan.known == 4)
    #expect(plan.time.tracked == 115 * 60 && plan.time.fromAI == 30 * 60)
    await again.move { at(600) }

    #expect(again.outcome == "0 failed, [] wait")
    #expect(desk.minutesToday().values.sorted() == [85])
    #expect(desk.app.change { $0.tasks.count } == 9)
    try desk.expectNothingWaits()
}

// MARK: - A link that is refused

@MainActor
@Test func `a reference with a key in it goes as text, and stops nothing`() async throws {
    let desk = try MoveDesk()
    let address = "https://example.com/tickets/42?token=abc"
    try desk.add("Ask for the report", reference: address, note: "On Monday.", from: 200, minutes: 25)

    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let task = try #require(desk.app.change { $0.tasks.first { $0.title == "Ask for the report" } })
    #expect(task.links.isEmpty)
    #expect(task.brief == "\(address)\n\nOn Monday.")
    #expect(task.time.map(\.minutes) == [25])

    // The same for one that is created here.
    let tracker = try desk.app.tracker(project: "globex-api")
    let made = try await tracker.createIssue(IssueDraft(id: UUID(), title: "Read it", reference: address))
    #expect(desk.app.change { state in state.tasks.first { $0.id == made.key }?.brief } == address)
}
