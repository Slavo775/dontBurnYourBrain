@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #285: time that the Tasks app sends to the project's own tracker is
// not added there from here as well.

/// A day before Web shop's time went to the Tasks app.
private let earlier = at(-2 * 1440)

// MARK: - Who sends it

@MainActor
@Test(arguments: [acmeHost, "ACME.Example"])
func `what Tasks sends to the project's own site is not sent from here`(logs: String) async throws {
    let desk = try ForwardDesk(logs: logs)
    try desk.copy.entry(0, 60, on: issue412)

    #expect(try await desk.send(desk.review()).isEmpty)
    // Nor by a press that started before the page knew, or by a second one.
    #expect(try await desk.send(desk.unawareReview()).isEmpty)
    #expect(try await desk.send(desk.unawareReview()).isEmpty)

    #expect(desk.writes.isEmpty)
    let row = try desk.row()
    #expect(row.worklogState == .forwarded(.sends(site: acmeHost)))
    #expect(!row.isSendable && !row.waitsForHim)
    let review = try desk.review()
    #expect(review.toSend == 0)
    #expect(review.forwards == .init(isAll: true, sends: true, waits: false, startsLater: false))
    #expect(try TimeReview.waitingCount(
        in: desk.context, now: at(600), calendar: prague, keepsTime: sampleKeepsTime,
        forward: { try desk.forwarding.forward(of: $0, on: $1, in: desk.context) },
    ) == 0)
    // Time still goes to the Tasks app itself.
    try await desk.sender().write([nineDay], since: nineDay, calendar: prague) { at(600) }
    #expect(desk.copy.made().count == 1)
}

@MainActor
@Test(arguments: [
    nil, "", "globex.example", "trello.com", "acme.example.com", "https://acme.example", "acme. example",
] as [String?])
func `time that Tasks sends nowhere, or to another site, goes from here`(logs: String?) async throws {
    let desk = try ForwardDesk(logs: logs)
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.ask()

    #expect(try desk.row().worklogState == .toSend)
    #expect(try desk.review().forwards == nil)
    try await desk.send(desk.review())

    #expect(desk.writes == ["add ACM-412 3600"])
    #expect(try desk.row().worklogState == .sent)
}

@MainActor
@Test func `once Tasks sends it nowhere again, the rows are to send as they were`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(0, 60, on: issue412)
    try desk.row().keep(wholeMinutes(90), in: desk.context)
    try desk.row().keep(comment: "Fixed the loop", in: desk.context)
    try await desk.ask()
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))

    desk.sends(to: "")
    try await desk.ask()

    let row = try desk.row()
    #expect(row.worklogState == .toSend && row.isSendable)
    #expect(row.toTracker == wholeMinutes(90) && row.comment == "Fixed the loop")
    try await desk.send(desk.review())
    #expect(desk.writes == ["add ACM-412 5400"])
}

@MainActor
@Test func `a project whose time does not go to Tasks is sent from here beside one that does`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    let mobileApp = desk.copy.desk.desk.issues.mobileApp
    mobileApp.useTracker(desk.webShop.trackerAccount)
    try desk.copy.entry(0, 60, on: issue412)
    try desk.copy.entry(60, 90, on: SampleData.issues[1], of: mobileApp)

    let steps = try await desk.send(desk.review())

    #expect(steps.map(\.issueKey) == ["ACM-415"])
    #expect(desk.writes == ["add ACM-415 1800"])
    #expect(try desk.review().forwards == .init(isAll: false, sends: true, waits: false, startsLater: false))
}

@MainActor
@Test func `the Tasks app and Trello as the project's own tracker stay as they were`() async throws {
    let desk = try ForwardDesk(logs: "trello.com")
    let own = desk.copy.desk
    try desk.copy.copy(own.desk.sideProject)
    desk.copy.app.change { $0.projects[1].logs = acmeHost }
    try own.entry(0, 60)
    try await desk.ask()

    #expect(try desk.forwarding.forward(of: own.desk.sideProject, on: nineDay, in: desk.context) == nil)
    #expect(try desk.forwarding.forward(of: own.project, on: nineDay, in: desk.context) == nil)
    try await desk.sender().write([nineDay], since: nineDay, calendar: prague) { at(600) }
    #expect(own.app.hours("T-5").count == 1)
}

// MARK: - When it is not known

enum Silence: CaseIterable {
    case notInstalled, disconnected, unreachable
}

@MainActor
@Test(arguments: Silence.allCases)
func `while Tasks gives no answer, what it sent waits, after a restart too`(silence: Silence) async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.ask()
    func goSilent() {
        switch silence {
        case .notInstalled: desk.isInstalled = false
        case .disconnected: desk.copy.app.change { $0.isAllowed = false }
        case .unreachable: desk.copy.app.fail("projects")
        }
    }
    desk.restart()

    goSilent()
    #expect(try await desk.sender().prepare(desk.unawareReview()).isEmpty)
    #expect(try desk.row().worklogState == .forwarded(.waits))
    #expect(try desk.review().forwards == .init(isAll: true, sends: false, waits: true, startsLater: false))
    goSilent()
    try await desk.send(desk.unawareReview())
    #expect(desk.writes.isEmpty)

    // It answers again, and it stopped sending meanwhile.
    desk.isInstalled = true
    desk.copy.app.change { $0.isAllowed = true }
    desk.sends(to: "")
    try await desk.send(desk.unawareReview())
    #expect(desk.writes == ["add ACM-412 3600"])
}

@MainActor
@Test func `no answer from a Tasks app that was never known to send it holds nothing back`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(0, 60, on: issue412)
    desk.isInstalled = false

    try await desk.send(desk.review())

    #expect(desk.writes == ["add ACM-412 3600"])
    // What a launch can't read counts as never known.
    let broken = TimeForwarding(kept: Data("{".utf8), writesTime: { true })
    #expect(try broken.forward(of: desk.webShop, on: nineDay, in: desk.context) == nil)
}

@MainActor
@Test func `with the copying or writing by itself off, or the Tasks app removed, it goes from here`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.ask()

    desk.writesTime = false
    #expect(try desk.row().worklogState == .toSend)
    desk.writesTime = true
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))

    try desk.copy.roster.stop(desk.webShop)
    #expect(try desk.row().worklogState == .toSend)
    #expect(desk.kept != nil)
    try await desk.ask()
    #expect(desk.kept == nil)

    try desk.copy.copy(desk.webShop)
    try await desk.ask()
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))
    try TrackerAccountRoster(context: desk.context, secrets: InMemorySecrets()).remove(desk.copy.desk.account)
    desk.forwarding.forget()
    #expect(desk.kept == nil)
    #expect(try desk.row().worklogState == .toSend)
    try await desk.send(desk.review())
    #expect(desk.writes == ["add ACM-412 3600"])
}

@MainActor
@Test func `an answer that comes after a newer one changes nothing`() async throws {
    let desk = try ForwardDesk(logs: "")
    let app = LateTasksApp(desk.copy.app) { @MainActor in
        desk.sends(to: acmeHost)
        try await desk.ask()
    }

    try await desk.forwarding.ask(in: desk.context) { _ in
        try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)
    }

    #expect(try desk.forwarding.forward(of: desk.webShop, on: nineDay, in: desk.context) == .sends(site: acmeHost))
}

@MainActor
@Test func `a question that was cancelled changes nothing`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try await desk.ask()
    desk.sends(to: "")
    let app = LateTasksApp(desk.copy.app) { withUnsafeCurrentTask { $0?.cancel() } }

    try await Task { @MainActor in
        try await desk.forwarding.ask(in: desk.context) { _ in
            try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)
        }
    }.value

    #expect(try desk.forwarding.forward(of: desk.webShop, on: nineDay, in: desk.context) == .sends(site: acmeHost))
}

// MARK: - What went from here before

@MainActor
@Test func `a worklog sent from here is still changed and removed from here, and never added again`() async throws {
    let desk = try ForwardDesk(logs: "")
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.send(desk.review())
    desk.sends(to: acmeHost)
    try await desk.ask()
    #expect(try desk.row().worklogState == .sent)
    #expect(try desk.review().forwards == nil)

    try desk.row().keep(wholeMinutes(120), in: desk.context)
    #expect(try await desk.send(desk.review()).map(\.action) == [.update])
    try desk.row().keep(isLeftOut: true, in: desk.context)
    #expect(try await desk.send(desk.review()).map(\.action) == [.remove])
    #expect(desk.writes == ["add ACM-412 3600", "update ACM-412 30001 7200", "remove ACM-412 30001"])

    try desk.row().keep(isLeftOut: false, in: desk.context)
    #expect(try await desk.send(desk.unawareReview()).isEmpty)
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))
}

@MainActor
@Test func `a worklog he deleted in the tracker is not added again when his hours change`() async throws {
    let desk = try ForwardDesk(logs: "")
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.send(desk.review())
    desk.sends(to: acmeHost)
    try await desk.jira.removeWorklog("30001", from: "ACM-412")
    try desk.row().keep(wholeMinutes(120), in: desk.context)

    #expect(try await desk.send(desk.review()).isEmpty)

    #expect(desk.jira.calls("add").count == 1)
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))
}

@MainActor
@Test(arguments: [true, false])
func `an add whose answer was lost is looked for, and not made again`(isThere: Bool) async throws {
    let desk = try ForwardDesk(logs: "")
    try desk.copy.entry(0, 60, on: issue412)
    if isThere {
        desk.jira.loseAnswer(toAdd: "ACM-412")
    } else {
        desk.jira.fail("add ACM-412", with: IssueTrackerError.noAnswer)
    }
    try await desk.send(desk.review())
    desk.sends(to: acmeHost)
    try await desk.ask()
    // Not known yet, so it is for him to send, which looks first.
    #expect(try desk.row().worklogState == .failed(.noAnswer))

    #expect(try await desk.send(desk.review()).isEmpty)

    #expect(desk.jira.calls("match").count == 1 && desk.jira.calls("add").count == 1)
    #expect(try desk.row().worklogState == (isThere ? .sent : .forwarded(.sends(site: acmeHost))))
}

@MainActor
@Test func `agents' time beside hours sent from here makes no second worklog`() async throws {
    let desk = try ForwardDesk(logs: "")
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.send(desk.review())
    desk.sends(to: acmeHost)
    let accepted = AcceptedProposal(day: nineDay, projectID: desk.webShop.id, issueKey: "ACM-412")
    accepted.minutes = 30
    accepted.start = at(60)
    accepted.trackerAccountID = desk.webShop.trackerAccount?.acceptedID
    desk.context.insert(accepted)
    try desk.context.save()

    #expect(try await desk.send(desk.review()).map(\.action) == [.update])

    #expect(desk.writes == ["add ACM-412 3600", "update ACM-412 30001 5400"])
}

@MainActor
@Test func `when Tasks starts to send while the sheet asks, the adds are dropped and the rest goes`() async throws {
    let desk = try ForwardDesk(logs: "")
    let (currency, checklist) = (SampleData.issues[1], SampleData.issues[2])
    try desk.copy.entry(60, 120, on: currency)
    try desk.copy.entry(120, 180, on: checklist)
    try await desk.send(desk.review())
    try desk.copy.entry(0, 60, on: issue412)
    try desk.row(currency.key).keep(wholeMinutes(90), in: desk.context)
    try desk.row(checklist.key).keep(isLeftOut: true, in: desk.context)
    let steps = try await desk.sender().prepare(desk.review())
    #expect(Set(steps.map(\.action)) == [.add, .update, .remove])

    desk.sends(to: acmeHost)
    try await desk.sender().send(steps) { sentTime }

    #expect(desk.writes.dropFirst(2) == ["remove ACM-398 30001", "update ACM-415 30002 5400"])
    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))
}

// MARK: - Days before

@MainActor
@Test func `a day before the time went to Tasks is not sent from here either, and says since when`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(-2 * 1440, -2 * 1440 + 60, on: issue412)

    #expect(try await desk.send(desk.unawareReview(earlier)).isEmpty)

    #expect(desk.writes.isEmpty)
    #expect(try desk.row("ACM-412", earlier).worklogState == .forwarded(.startsLater(nineDay)))
    #expect(try desk.review(earlier).forwards == .init(isAll: true, sends: false, waits: false, startsLater: true))
    // Without an answer it says the same.
    desk.isInstalled = false
    try await desk.ask()
    #expect(try desk.row("ACM-412", earlier).worklogState == .forwarded(.startsLater(nineDay)))
}

@MainActor
@Test func `a day that went to Tasks before he switched it off and on again counts as sent there`() async throws {
    let desk = try ForwardDesk(logs: acmeHost)
    try desk.copy.entry(0, 60, on: issue412)
    try await desk.sender().write([nineDay], since: nineDay, calendar: prague) { at(600) }
    try desk.copy.copy(desk.webShop, at: at(1440))
    try await desk.ask()

    #expect(try desk.row().worklogState == .forwarded(.sends(site: acmeHost)))
}

// MARK: - What Tasks says, and what the form shows

@Test func `a project's site is a host in small letters, and anything else is nowhere`() async throws {
    let app = StandInTasksApp()
    func site(_ logs: String?) async throws -> String? {
        app.change { $0.projects[0].logs = logs }
        return try await app.tracker().scopes().first?.sendsTimeTo
    }
    #expect(try await site("Acme.Example") == "acme.example")
    #expect(try await site("127.0.0.1:8099") == "127.0.0.1:8099")
    for nowhere in [nil, "", "acme example", "acme\n.example", String(repeating: "a", count: 256)] {
        #expect(try await site(nowhere) == nil)
    }

    let odd = ScriptedTasksApp.afterHello { _, id in
        #"{"id":\#(id),"ok":true,"result":{"projects":[{"slug":"acme-web","name":"Acme web","logs":7}]}}"#
    }
    let scopes = try await TasksAppTracker(address: acmeTasksAddress, project: nil, program: odd).scopes()
    #expect(scopes.map(\.id) == ["acme-web"] && scopes.first?.sendsTimeTo == nil)
}

@MainActor
@Test func `the form and the sheet name the site only for a project of Tasks that sends there`() async throws {
    let desk = try ForwardDesk(copies: false)
    desk.copy.app.change {
        $0.projects.append(StandInProject(slug: "web-shop", name: "Web shop", logs: "ACME.example"))
    }
    let choice = desk.copy.choice()
    #expect(choice.siteOfTime == nil)
    await choice.load()

    #expect(choice.scope == "web-shop" && choice.siteOfTime == acmeHost)
    #expect(choice.scopes.named(as: desk.webShop.name)?.siteOfTime(of: desk.webShop) == acmeHost)
    #expect(choice.scopes.named(as: "Side project") == nil)
    choice.scope = "globex-api"
    #expect(choice.siteOfTime == nil)
    choice.scope = nil
    #expect(choice.siteOfTime == nil)
}
