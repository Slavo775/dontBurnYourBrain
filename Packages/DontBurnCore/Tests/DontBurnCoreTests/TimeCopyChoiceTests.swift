@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: where he has a project's time also go, once he confirmed it.

@MainActor
@Test func `a new project for tickets of Jira is private there before its first task`() async throws {
    let desk = try CopyDesk(copies: false)
    let choice = desk.choice()
    #expect(choice.isPrivate)
    await choice.load()
    #expect(choice.scopes.map(\.id) == ["acme-web", "globex-api"])
    #expect(choice.scope == nil && choice.canMakeScope && !choice.mayShowTitles)
    #expect(try desk.place() == nil)

    await choice.start(at: nine)
    #expect(try desk.place()?.scope == desk.app.change { $0.projects.last?.slug })
    #expect(try desk.place()?.since == nineDay)
    try desk.entry(0, 30, on: SampleData.issues[0])
    try await desk.desk.write()
    #expect(desk.app.operations == ["projects", "addProject", "list", "create", "logTime"])
    #expect(desk.app.change { $0.projects.last?.isPrivate } == true)
    #expect(desk.made().count == 1)
}

@MainActor
@Test func `the project of its name is chosen, and that titles may show there is said for Jira alone`() async throws {
    let desk = try CopyDesk(copies: false)
    desk.app.change { $0.projects.append(StandInProject(slug: "Web-shop", name: "Web-shop")) }
    let choice = desk.choice()
    await choice.load()
    #expect(choice.scope == "Web-shop" && !choice.canMakeScope && choice.mayShowTitles)

    // He chose another one, which loading again leaves as it is.
    choice.scope = "globex-api"
    await choice.load()
    #expect(choice.scope == "globex-api")
    await choice.start(at: nine)
    #expect(try desk.place()?.scope == "globex-api")
    #expect(!desk.app.operations.contains("addProject"))

    desk.webShop.useTracker(nil)
    let own = desk.choice()
    await own.load()
    #expect(!own.isPrivate && own.scope == "Web-shop" && !own.mayShowTitles)
}

@MainActor
@Test func `whether titles may show follows the project he chose, and the tracker his has later`() async throws {
    let desk = try CopyDesk(copies: false)
    desk.app.change { $0.projects.append(StandInProject(slug: "Web-shop", name: "Web shop", isPrivate: true)) }
    let choice = desk.choice()
    await choice.load()
    #expect(choice.scope == "Web-shop" && !choice.mayShowTitles)
    choice.scope = "globex-api"
    #expect(choice.mayShowTitles)
    // A new one is as private as he makes it.
    choice.scope = nil
    #expect(!choice.mayShowTitles)
    choice.isPrivate = false
    #expect(choice.mayShowTitles)

    choice.scope = "Web-shop"
    await choice.start(at: nine)
    let place = try #require(try desk.place())
    #expect(place.isPrivate && !TimeCopyRoster.mayShowTitles(of: desk.webShop, at: place))
    try desk.copy(desk.webShop, to: "globex-api")
    let open = try #require(try desk.place())
    #expect(TimeCopyRoster.mayShowTitles(of: desk.webShop, at: open))
    desk.webShop.useTracker(nil)
    #expect(!TimeCopyRoster.mayShowTitles(of: desk.webShop, at: open))
}

@MainActor
@Test func `only failures of days that still go there are told, not those of before he chose it`() async throws {
    let desk = try CopyDesk()
    try desk.entry(0, 30, on: SampleData.issues[0])
    desk.app.change { $0.isAllowed = false }
    try await desk.desk.write()
    let copies = try desk.desk.context.fetch(FetchDescriptor<TimeCopy>())
    #expect(try TimeCopyRoster.failures(at: #require(try desk.place()), among: copies).count == 1)

    // Chosen again days later, the day before that is looked at no more.
    try desk.copy(desk.webShop, at: at(3 * 1440))
    #expect(try TimeCopyRoster.failures(at: #require(try desk.place()), among: copies).isEmpty)
}

@MainActor
@Test func `an open project of that name is never taken for the private one he asked for`() async throws {
    let desk = try CopyDesk(copies: false)
    let choice = desk.choice()
    await choice.load()
    #expect(choice.isPrivate && choice.canMakeScope)
    // Made there meanwhile, with another mark between the words.
    desk.app.change { $0.projects.append(StandInProject(slug: "webshop", name: "WEB/Shop")) }
    await choice.start(at: nine)
    #expect(choice.error as? IssueTrackerError == .scopeNotPrivate)
    #expect(try desk.place() == nil)

    // Asked again, it is there to choose, with a word about who reads it.
    await choice.load()
    #expect(choice.scope == "webshop" && !choice.canMakeScope && choice.mayShowTitles)
}

@MainActor
@Test func `a Tasks app that does not answer switches nothing on, and asked again it does`() async throws {
    let desk = try CopyDesk(copies: false)
    desk.app.change { $0.isAllowed = false }
    let choice = desk.choice()
    await choice.load()
    #expect(choice.error as? TasksAppError == .disconnected)
    await choice.start(at: nine)
    #expect(try desk.place() == nil)

    desk.app.change { $0.isAllowed = true }
    await choice.load()
    // Made, but the answer is lost, so it is there the next time.
    desk.app.loseAnswer(to: "addProject")
    await choice.start(at: nine)
    #expect(choice.error as? IssueTrackerError == .noAnswer)
    #expect(try desk.place() == nil)
    await choice.load()
    #expect(choice.scope == desk.app.change { $0.projects.last?.slug } && !choice.canMakeScope)
    await choice.start(at: nine)
    #expect(try desk.place() != nil)
    #expect(desk.app.change { $0.projects.count } == 3)
}

@MainActor
@Test func `only a tracked project beside another account than its own can have its time there`() throws {
    let desk = try CopyDesk(copies: false)
    let accounts = try desk.desk.context.fetch(FetchDescriptor<TrackerAccount>())
    #expect(accounts.contains { $0.kind == .jira } && accounts.contains { $0.kind == .tasksApp })
    #expect(TimeCopyRoster.account(for: desk.webShop, among: accounts)?.id == desk.desk.account.id)
    #expect(TimeCopyRoster.account(for: desk.webShop, among: accounts.filter { $0.kind != .tasksApp }) == nil)
    #expect(TimeCopyRoster.account(for: desk.desk.project, among: accounts) == nil)
    desk.webShop.isTimeTracked = false
    #expect(TimeCopyRoster.account(for: desk.webShop, among: accounts) == nil)
}

private extension TimeCopyChoice {
    /// Why the tracker did not do it, or `nil`.
    var error: (any Error)? {
        if case let .failed(error) = stage {
            return error
        }
        return nil
    }
}
