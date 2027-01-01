@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #279: a move takes a ticket's task over only in the project he chose,
// and says when another project has time of the same days for it.

private let today = "2026-01-15"

private extension MoveDesk {
    /// Puts a project named Archive there, with a task made for `link`, as a file of hours makes one.
    func archive(_ id: String, link: String, minutes: Int?) {
        app.change { state in
            state.projects.append(StandInProject(slug: "archive", name: "Archive"))
            state.tasks.append(StandInTask(
                id: id, title: "From the archive", project: "archive", status: "done", links: [link],
                time: minutes.map { [StandInEntry(id: "h1", day: today, start: "10:00", minutes: $0)] } ?? [],
            ))
        }
    }

    /// The task `title` of Data platform there.
    func task(_ title: String) -> StandInTask? {
        app.change { state in state.tasks.first { $0.title == title && $0.project == "Data-platform" } }
    }
}

@Test(arguments: [
    ("GLX-101", "glx-101"),
    ("https://acme.example/browse/GLX-101", "glx-101"),
    ("https://acme.example/browse/glx-101/?focusedId=7#comment", "glx-101"),
    ("https://trello.com/c/Ab12Cd34/9-fix-the-footer", "https://trello.com/c/ab12cd34"),
    ("https://example.com/tickets/42/", "https://example.com/tickets/42"),
    ("https://example.com/board?selected=GLX-101", "https://example.com/board"),
])
func `two links name one ticket by its key, its card or its address`(link: String, target: String) {
    #expect(TasksApp.target(of: link) == target)
}

@MainActor
@Test func `a ticket's task in another project stays as it is, and the new one has the ticket`() async throws {
    let desk = try MoveDesk()
    desk.archive("T-40", link: "GLX-101", minutes: nil)
    let archived = desk.app.change { $0.tasks[5] }
    let move = desk.move()
    await move.count(at: at(600))
    // It has no time, so there is nothing to say of it.
    #expect(move.plan?.new == 4 && move.plan?.elsewhere.isEmpty == true)

    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.app.change { $0.tasks[5] } == archived)
    let retry = try #require(desk.task("Retry the nightly import"))
    #expect(retry.links == ["GLX-101"])
    #expect(retry.time.map(\.minutes).sorted() == [30, 30, 60])
    try desk.expectNothingWaits()
}

@MainActor
@Test func `time of the same days in another project is named, and goes once when he chooses that one`() async throws {
    let desk = try MoveDesk()
    desk.archive("T-40", link: "https://acme.example/browse/GLX-101", minutes: 60)
    let move = desk.move()
    await move.count(at: at(600))
    #expect(move.plan?.elsewhere == [.init(title: "Retry the nightly import", scope: "archive")])
    #expect(move.plan?.new == 4 && move.plan?.time.tracked == 300 * 60)

    move.scope = "archive"
    await move.count(at: at(600))
    #expect(move.plan?.elsewhere.isEmpty == true)
    #expect(move.plan?.new == 3 && move.plan?.time.tracked == 240 * 60)
    await move.move { at(600) }

    #expect(move.outcome == "0 failed, [] wait")
    #expect(desk.minutesToday() == ["T-40": 60])
    #expect(desk.app.change { $0.tasks.count } == 9)
}

@MainActor
@Test func `the ticket's task of the project comes before the same ticket's of another`() async throws {
    let desk = try MoveDesk()
    // The app goes through T-40 first.
    desk.archive("T-40", link: "GLX-101", minutes: 60)
    desk.bringFileOfHours()
    desk.app.change { $0.tasks[6].links = ["https://acme.example/browse/GLX-101?filter=mine"] }
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    // The one is open now, and the other as it was.
    let states = desk.app.change { state in state.tasks[5 ... 6].map { "\($0.id) \($0.status)" } }
    #expect(states == ["T-40 done", "T-6 doing"])
    #expect(desk.minutesToday() == ["T-6": 60, "T-40": 60])
}

@MainActor
@Test func `a refused link goes as text also while another project has its ticket`() async throws {
    let desk = try MoveDesk()
    let address = "https://example.com/tickets/7?token=abc"
    try desk.add("Ask for the report", reference: address, note: "On Monday.", from: 200, minutes: 25)
    desk.archive("T-40", link: "https://example.com/tickets/7", minutes: nil)
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let task = try #require(desk.task("Ask for the report"))
    #expect(task.links.isEmpty)
    #expect(task.brief == "\(address)\n\nOn Monday.")
}

@MainActor
@Test func `two own tasks of one title stay two, and one that he made there by hand stays his`() async throws {
    let desk = try MoveDesk()
    let title = "Retry the nightly import"
    try OwnTaskRoster(context: desk.desk.context).mark(desk.retry, as: .done)
    try desk.add(title, note: "Second thoughts.", from: 200, minutes: 25)
    desk.app.change { state in
        state.projects.append(StandInProject(slug: "Data-platform", name: "Data platform"))
        state.tasks.append(StandInTask(id: "T-6", title: title, project: "Data-platform"))
    }
    let byHand = desk.app.change { $0.tasks[5] }
    let move = await desk.moveAll()

    #expect(move.outcome == "0 failed, [] wait")
    let tasks = desk.app.change { state in state.tasks.filter { $0.title == title } }
    #expect(tasks.count == 3 && tasks.first == byHand)
    #expect(Set(tasks.dropFirst().map(\.brief)) == ["Three tries.\nThen it gives up.", "Second thoughts."])
    #expect(Set(tasks.dropFirst().map(\.status)) == ["done", "doing"])
}

// MARK: - Time that came with a file stays on its task

@MainActor
@Test func `a row whose time came with a file keeps its issue, and its record while it is empty`() async throws {
    let desk = try MoveDesk()
    desk.bringFileOfHours()
    await desk.moveAll()
    #expect(desk.minutesToday() == ["T-6": 60])
    let (file, footer) = try (desk.desk.row("T-6", since: nineDay), TasksAppDesk.footer)
    #expect(throws: TimeReviewError.thereFromElsewhere) {
        try file.relink(to: footer, in: desk.desk.context, at: at(600))
    }

    // Given to another task one entry at a time, and then back again.
    let entries = file.entries
    let task = try #require(file.issue)
    try entries.forEach { try $0.link(fitting: footer) }
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-1": 60, "T-6": 60])
    try entries.forEach { try $0.link(fitting: task) }
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.minutesToday() == ["T-6": 60])
}
