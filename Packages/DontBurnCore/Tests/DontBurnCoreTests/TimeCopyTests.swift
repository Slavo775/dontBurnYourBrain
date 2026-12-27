@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: the time of a project with another tracker, or with none, is
// also written to the Tasks app, by itself, in exact minutes and apart from
// what goes to its own tracker.

private let (checkout, release) = (SampleData.issues[0], SampleData.issues[2])

// MARK: - What it was for

@MainActor
@Test func `each ticket is one task with its link, on every day, in exact minutes`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 32, on: checkout, note: "Read the log")
    try desk.entry(40, 47.5, on: checkout)
    try desk.entry(60, 81, on: release)
    // Of the day before he switched it on.
    try desk.entry(-1440, -1400, on: checkout)
    try await desk.desk.write()

    #expect(desk.made() == [
        "Checkout redirect loops on the payment page, ACM-412, 15 10:00 39 Read the log",
        "Release checklist for the mobile app, ACM-398, 15 11:00 21",
    ])
    let first = desk.app.change { $0.tasks[5] }
    #expect(first.project == "acme-web" && first.status == "doing")
    #expect(first.links == ["https://acme.example/browse/ACM-412"])

    // The next day goes to the same task, also when it has another title there by now.
    desk.app.change { $0.tasks[5].title = "Checkout" }
    try desk.entry(1440, 1500, on: checkout)
    try await desk.desk.write(at: at(2000))
    #expect(desk.made()[0] == "Checkout, ACM-412, 15 10:00 39 Read the log, 16 10:00 60")
    #expect(desk.made().count == 2)

    // Nothing changed, so nothing is written.
    let calls = desk.app.calls.count
    try await desk.desk.write(at: at(2000))
    #expect(desk.app.calls.count == calls)
}

@MainActor
@Test func `time with no issue goes to the task for the rest, a meeting to the one for meetings`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 7, on: nil)
    try desk.entry(10, 40, on: nil, kind: .meeting, note: "Planning")
    try desk.entry(50, 65, on: checkout, kind: .meeting)
    // Acme's breaks do not count.
    desk.webShop.workspace?.breaksCount = false
    try desk.entry(70, 80, on: nil, kind: .break)
    try await desk.desk.write()

    #expect(desk.made() == [
        "Time without a task, 15 10:00 7",
        "Meetings, 15 10:10 30 Planning",
        "Checkout redirect loops on the payment page, ACM-412, 15 10:50 15",
    ])
}

@MainActor
@Test func `a card goes by its address, so the same number on two boards is two tasks`() async throws {
    let desk = try CopyDesk(copies: false)
    let project = desk.desk.desk.sideProject
    try desk.copy(project, to: "personal")
    let card = SampleData.trelloCards[0]
    let other = DontBurnCore.Issue(
        trackerKind: .trello, key: card.key, title: "Book the venue",
        webAddress: URL(string: "https://trello.com/c/Other012"),
    )
    try desk.entry(0, 30, on: card, of: project)
    try desk.entry(30, 50, on: other, of: project)
    // One known by its number alone has no link, since the number means nothing elsewhere.
    try desk.entry(50, 60, on: DontBurnCore.Issue(trackerKind: .trello, key: "#31", title: ""), of: project)
    try await desk.desk.write()

    #expect(desk.made() == [
        "Sketch the landing page, SmpLe012, 15 10:00 30", "Book the venue, Other012, 15 10:30 20", "#31, 15 10:50 10",
    ])
}

@MainActor
@Test func `a typed key goes as the ticket's link, and an own task by its title`() async throws {
    let desk = try CopyDesk(copies: false)
    let project = desk.desk.desk.issues.mobileApp
    project.usesOwnTasks = true
    let task = try OwnTaskRoster(context: desk.desk.context).create(title: "App icon", reference: "note 7", in: project)
    try desk.copy(project)
    try desk.entry(0, 30, on: DontBurnCore.Issue(trackerKind: nil, key: "ACM-9", title: ""), of: project)
    let entry = try desk.entry(30, 50, on: task.issue, of: project)
    try await desk.desk.write()

    #expect(desk.made() == ["ACM-9, ACM-9, 15 10:00 30", "App icon, 15 10:30 20"])

    // Renamed here, it is still that task there.
    try OwnTaskRoster(context: desk.desk.context).edit(task, title: "App icon, blue", reference: "", note: "")
    entry.end = at(55)
    try desk.desk.context.save()
    try await desk.desk.write()
    #expect(desk.made()[1] == "App icon, 15 10:30 25")
}

@MainActor
@Test func `agents' time he accepted goes to the same task as theirs`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: checkout)
    let accepted = AcceptedProposal(day: nineDay, projectID: desk.webShop.id, issueKey: checkout.key)
    accepted.minutes = 45
    accepted.start = at(5)
    desk.desk.context.insert(accepted)
    try desk.desk.context.save()
    try await desk.desk.write()

    #expect(desk.made() == ["Checkout redirect loops on the payment page, ACM-412, 15 10:00 30, 15 10:05 45 agents"])
}

@MainActor
@Test func `each project goes to its own place there, and one that stays off goes nowhere`() async throws {
    let desk = try CopyDesk()
    let (mobileApp, sideProject) = (desk.desk.desk.issues.mobileApp, desk.desk.desk.sideProject)
    try desk.copy(sideProject, to: "globex-api", at: at(-1440))
    try desk.entry(0, 30, on: checkout)
    try desk.entry(30, 45, on: nil, of: sideProject)
    try desk.entry(45, 55, on: nil, of: mobileApp)
    try desk.entry(-1440, -1420, on: nil, of: sideProject)
    try desk.entry(-1400, -1390, on: checkout)
    let dayBefore = nineDay.addingTimeInterval(-86400)
    try await desk.desk.write(since: dayBefore)

    // Today first, and the day before only where it was on by then.
    #expect(desk.made() == [
        "Checkout redirect loops on the payment page, ACM-412, 15 10:00 30",
        "Time without a task, 14 10:00 20, 15 10:30 15",
    ])
    #expect(desk.app.change { $0.tasks.dropFirst(5).map(\.project) } == ["acme-web", "globex-api"])
}

// MARK: - Beside its own tracker

@MainActor
@Test func `what goes to Jira and what is written there never change each other`() async throws {
    let desk = try CopyDesk()
    let jira = WorklogTracker()
    try desk.entry(0, 32, on: checkout)
    try desk.entry(60, 81, on: release)
    try desk.desk.row(checkout.key).keep(2 * 3600, in: desk.desk.context)
    try desk.desk.row(checkout.key).keep(comment: "For the customer", in: desk.desk.context)
    try desk.desk.row(release.key).keep(isLeftOut: true, in: desk.desk.context)
    try await desk.desk.write()
    let there = desk.made()
    #expect(there.map { $0.suffix(11) } == ["15 10:00 32", "15 11:00 21"])
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<WorklogPush>()) == 0)

    let sender = desk.desk.sender(jira: jira)
    try await sender.send(sender.prepare(desk.desk.review())) { sentTime }
    #expect(jira.calls("add") == ["add ACM-412 7200"])
    #expect(try desk.desk.row(checkout.key).worklogState == .sent)
    try await desk.desk.write()
    #expect(desk.made() == there)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 2)
}

// MARK: - When it goes

@MainActor
@Test func `what ended is there while the rest still runs, which follows once it ended too`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 10, on: checkout)
    let running = try desk.entry(15, nil, on: checkout)
    try desk.entry(12, nil, on: release)
    try await desk.desk.write(at: at(20))
    #expect(desk.made() == ["Checkout redirect loops on the payment page, ACM-412, 15 10:00 10"])

    running.end = at(25)
    try desk.desk.context.save()
    try await desk.desk.write(at: at(30))
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 20 owner"])
}

@MainActor
@Test func `switched off nothing goes, and on again it goes from that day on, also to another place`() async throws {
    let desk = try CopyDesk()
    try desk.roster.stop(desk.webShop)
    #expect(try desk.place() == nil)
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    #expect(desk.app.calls.isEmpty)

    try desk.copy(desk.webShop, at: at(600))
    try await desk.desk.write()
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])

    // Another place the same day takes the day with it, though the first one has a task with that ticket.
    try desk.copy(desk.webShop, to: "globex-api", at: at(700))
    entry.end = at(40)
    try desk.desk.context.save()
    try await desk.desk.write(at: at(700))
    #expect(desk.app.hours("T-6").isEmpty)
    #expect(desk.app.hours("T-7") == ["h1 2026-01-15 10:00 40 owner"])
    #expect(desk.app.change { $0.tasks[6].project } == "globex-api")
}

@MainActor
@Test func `a ticket's task is looked for in the project he chose, and in no other`() async throws {
    let desk = try CopyDesk()
    desk.app.change { state in
        // In a project that agents of others read, and done in the one he chose, as he wrote its address.
        state.tasks[4].links = ["https://acme.example/browse/ACM-412"]
        state.tasks[0].links = ["acm-398"]
        state.tasks[0].status = "done"
    }
    #expect(desk.app.change { $0.tasks[4].project } == "globex-api")
    #expect(desk.app.change { $0.tasks[0].project } == "acme-web")
    try desk.entry(0, 30, on: checkout)
    try desk.entry(30, 50, on: release)
    try await desk.desk.write()

    #expect(desk.app.hours("T-5").isEmpty)
    #expect(desk.app.hours("T-1") == ["h1 2026-01-15 10:30 20 owner"])
    #expect(desk.made() == ["Checkout redirect loops on the payment page, ACM-412, 15 10:00 30"])
}

@MainActor
@Test func `days before time went by itself go too, from the day the project was switched on`() async throws {
    let desk = try CopyDesk(copies: false)
    try desk.copy(desk.webShop, at: at(-3 * 1440))
    for day in [-4.0, -3, -1, 0] {
        try desk.entry(day * 1440, day * 1440 + 30, on: checkout)
    }
    try await desk.desk.write(since: nineDay)
    #expect(desk.made() == [
        "Checkout redirect loops on the payment page, ACM-412, 12 10:00 30, 14 10:00 30, 15 10:00 30",
    ])
}

@MainActor
@Test func `a link the app refuses leaves the time a task with the title alone`() async throws {
    let desk = try CopyDesk()
    let secret = DontBurnCore.Issue(
        trackerKind: .jira, key: "ACM-7", title: "Rotate the key",
        webAddress: URL(string: "https://acme.example/browse/ACM-7?token=abc"),
    )
    try desk.entry(0, 30, on: secret)
    try await desk.desk.write()
    try desk.entry(1440, 1450, on: secret)
    try await desk.desk.write(at: at(2000))
    #expect(desk.made() == ["Rotate the key, 15 10:00 30, 16 10:00 10"])
}

@MainActor
@Test func `a project that is not tracked, or on the Tasks app itself, is not copied`() async throws {
    let desk = try CopyDesk()
    try desk.copy(desk.desk.project, to: "acme-web")
    try desk.desk.entry(100, 130)
    try desk.entry(0, 30, on: checkout)
    desk.webShop.isTimeTracked = false
    try desk.desk.context.save()
    try await desk.desk.write()

    // Data platform's entry went to its own task, once.
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 11:40 30 owner"])
    #expect(desk.app.change { $0.tasks.count } == 5)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
}

@MainActor
@Test func `switching it on is a moment to write, whatever days it changes`() {
    let place = TimeCopyPlace(projectID: UUID(), trackerAccountID: UUID(), scope: "acme-web", since: nineDay)
    #expect(TimeReview.days(changedBy: [place], now: nine, calendar: prague) == [])
}
