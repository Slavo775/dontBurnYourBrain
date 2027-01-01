@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: the app there keeps the same day, start and length once. So a
// stretch that is for something else now, or of another project, must not
// meet itself there, and be gone with its old record.

private let (checkout, release) = (SampleData.issues[0], SampleData.issues[2])

private extension CopyDesk {
    /// Acme's Mobile app, whose time goes to the same place as Web shop's.
    func mobileApp() throws -> Project {
        let project = desk.desk.issues.mobileApp
        try copy(project)
        return project
    }
}

@MainActor
@Test(arguments: [false, true])
func `an entry of another project now keeps its hours, on the one task of its ticket`(isBack: Bool) async throws {
    let desk = try CopyDesk()
    let other = try desk.mobileApp()
    // Whichever of the two places comes first.
    let entry = try desk.entry(0, 30, on: checkout, of: isBack ? other : desk.webShop)
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])

    try entry.assign(isBack ? desk.webShop : other)
    try entry.link(fitting: checkout)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(desk.app.change { $0.tasks.count } == 6)
    let kept = try desk.desk.context.fetch(FetchDescriptor<TimeCopy>())
    #expect(kept.map(\.projectID) == [isBack ? desk.webShop.id : other.id])
}

@MainActor
@Test func `an entry of a project on the Tasks app itself leaves the copy, and is there once`() async throws {
    let desk = try CopyDesk()
    desk.app.change { $0.tasks[0].links = ["ACM-412"] }
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])

    // The rows go before the copies, so for a moment the task has both, one of them a minute later.
    entry.workspace = desk.desk.project.workspace
    try entry.assign(desk.desk.project)
    try entry.link(fitting: TasksAppDesk.footer)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-1") == ["h2 2026-01-15 10:01 30 owner"])
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
    #expect(try desk.desk.row("T-1", since: nineDay).worklogState == .sent)
}

@MainActor
@Test func `two tickets of one task there never take each other's hours along`() async throws {
    let desk = try CopyDesk()
    desk.app.change { $0.tasks[0].links = ["ACM-412", "ACM-398"] }
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    try entry.link(fitting: release)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])

    // The removal does not get through, so the new one waits with it.
    try entry.link(fitting: checkout)
    try desk.desk.context.save()
    desk.app.fail("editTime", with: IssueTrackerError.noAnswer)
    try await desk.desk.write()
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.failure() == .noAnswer)
    try await desk.desk.write()
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.failure() == nil)
}

@MainActor
@Test(arguments: [false, true])
func `two of one length at one time are two there, also when the second one's answer was lost`(
    isLost: Bool,
) async throws {
    let desk = try CopyDesk()
    let other = try desk.mobileApp()
    let context = desk.desk.context
    let first = try desk.entry(0, 30, on: checkout)
    let second = try desk.entry(0, 30, on: checkout, of: other)
    if isLost {
        // The first of the two, the one that only finds that one, and then the one a minute later.
        let program = LosingTasksApp(desk.app, call: 3, of: "logTime")
        try await desk.desk.sender(through: program).write([nineDay], since: nineDay, calendar: prague) { at(600) }
    }
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner", "h2 2026-01-15 10:01 30 owner"])
    #expect(try context.fetch(FetchDescriptor<TimeCopy>()).allSatisfy { $0.failure == nil })

    // Each takes only its own away.
    context.delete(first)
    try context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").count == 1)
    context.delete(second)
    try context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6").isEmpty)
}

@MainActor
@Test func `a number the app gives again is the new one's, and the old one is told as removed there`() async throws {
    let desk = try CopyDesk()
    let other = try desk.mobileApp()
    let first = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    // He removes it there, and the next one gets its number.
    desk.app.change { $0.tasks[5].time = [] }
    try desk.entry(0, 30, on: checkout, of: other)
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])

    first.end = at(40)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(try desk.failure() == .changedThere)
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])
    desk.desk.context.delete(first)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 1)
}

// MARK: - While the app answers

@MainActor
@Test func `his Send waits for the one copy that is on its way, goes first, and the rest stays due`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: checkout)
    try desk.entry(30, 60, on: release)
    let click = Click()
    let program = InterruptedTasksApp(desk.app, before: "logTime") { click.send([]) }
    let sender = desk.desk.sender(through: program)
    click.sender = sender
    await #expect(throws: WorklogSenderError.busy) {
        try await sender.write([nineDay], since: nineDay, calendar: prague) { at(600) }
    }
    try await click.sending?.value
    #expect(desk.made() == ["Checkout redirect loops on the payment page, ACM-412, 15 10:00 30"])

    try await desk.desk.write()
    #expect(desk.made().count == 2)
}

@MainActor
@Test(arguments: ["the entry", "the switch", "the account"])
func `what he takes away while the app answers takes nothing down`(what: String) async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    try desk.entry(30, 60, on: release)
    let context = desk.desk.context
    let (roster, webShop, account) = (desk.roster, desk.webShop, desk.desk.account)
    let program = InterruptedTasksApp(desk.app, before: "logTime") {
        switch what {
        case "the entry": context.delete(entry)
        case "the switch": try roster.stop(webShop)
        default: context.delete(account)
        }
        try context.save()
    }
    try await desk.desk.sender(through: program).write([nineDay], since: nineDay, calendar: prague) { at(600) }
    // The one on its way is there, and the other only when nothing stopped it.
    #expect(desk.made().count == (what == "the entry" ? 2 : 1))

    try await desk.desk.write()
    if what == "the entry" {
        #expect(desk.app.hours("T-6").isEmpty)
        #expect(desk.app.hours("T-7") == ["h1 2026-01-15 10:30 30 owner"])
    }
}
