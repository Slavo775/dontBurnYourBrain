@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #209: time on an own task is an ordinary entry, linked through an
// issue link of the own kind with no account. A project may use own tasks
// alone or beside its Jira or Trello account, and switching them off hides
// its tasks without deleting them or the links to them.

/// An open task of `project` in the store of `links`, with own tasks switched on for it.
private func task(_ title: String, of project: Project, in links: StoredLinks) throws -> OwnTask {
    project.usesOwnTasks = true
    return try OwnTaskRoster(context: links.context).create(title: title, in: project)
}

// MARK: - Beside an account

@Test(arguments: IssueOwnerKind.allCases)
func `with Jira and own tasks, a Jira issue links with the account, a task with none, a typed key as Jira's`(
    kind: IssueOwnerKind,
) throws {
    let links = try StoredLinks()
    let footer = try task("Fix the footer", of: links.setup.webShop, in: links)
    let onJira = try links.setup.owner(kind, on: links.setup.webShop)
    let onTask = try links.setup.owner(kind, on: links.setup.webShop)
    let typed = try links.setup.owner(kind, on: links.setup.webShop)

    try onJira.link(links.setup.acm412, from: links.setup.acmeJira)
    try onTask.link(footer.issue, from: nil)
    try typed.link(fitting: links.setup.typed)

    #expect(onJira.issueLink?.trackerAccount === links.setup.acmeJira)
    #expect(onTask.issueLink?.issue == footer.issue)
    #expect(onTask.issueLink?.trackerKind == .ownTasks)
    #expect(onTask.issueLink?.trackerAccount == nil)
    #expect(typed.issueLink?.trackerKind == .jira)
    #expect(typed.issueLink?.trackerAccount === links.setup.acmeJira)
}

@Test(arguments: IssueOwnerKind.allCases)
func `a task given with an account is refused, and the link before stays`(kind: IssueOwnerKind) throws {
    let links = try StoredLinks()
    let footer = try task("Fix the footer", of: links.setup.webShop, in: links)
    let owner = try links.setup.owner(kind, on: links.setup.webShop)
    try owner.link(links.setup.acm412, from: links.setup.acmeJira)
    let earlier = try #require(owner.issueLink)

    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(footer.issue, from: links.setup.acmeJira) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(footer.issue, from: links.setup.globexJira) }

    #expect(owner.issueLink === earlier)
    #expect(earlier.issue == links.setup.acm412)
}

@Test func `beside a Trello account a task links too, with no account`() throws {
    let links = try StoredLinks()
    let board = TrackerAccount(kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Acme Trello")
    links.context.insert(board)
    links.setup.mobileApp.trackerAccount = board
    let screenshots = try task("App store screenshots", of: links.setup.mobileApp, in: links)
    let entry = try links.setup.owner(.entry, on: links.setup.mobileApp)

    try entry.link(screenshots.issue, from: nil)

    #expect(entry.issueLink?.trackerKind == .ownTasks)
    #expect(entry.issueLink?.trackerAccount == nil)
    #expect(screenshots.issue.linkable(for: links.setup.mobileApp)?.account == nil)
}

// MARK: - Alone, off, and without tracked time

@Test(arguments: IssueOwnerKind.allCases)
func `with own tasks alone, a task links and a typed key stays typed by hand`(kind: IssueOwnerKind) throws {
    let links = try StoredLinks()
    let screenshots = try task("App store screenshots", of: links.setup.mobileApp, in: links)
    let onTask = try links.setup.owner(kind, on: links.setup.mobileApp)
    let typed = try links.setup.owner(kind, on: links.setup.mobileApp)

    try onTask.link(screenshots.issue, from: nil)
    try typed.link(links.setup.typed, from: nil)

    #expect(onTask.issueLink?.issue == screenshots.issue)
    #expect(typed.issueLink?.issue == links.setup.typed)
    #expect(typed.issueLink?.trackerKind == nil)
    #expect(links.setup.typed.linkable(for: links.setup.mobileApp)?.issue.trackerKind == nil)
}

@Test func `a task's link reads back from the store as the task's issue, of its own kind and with no account`(
) throws {
    let links = try StoredLinks()
    let footer = try task("Fix the footer", of: links.setup.webShop, in: links)

    try links.entry.link(footer.issue, from: nil)
    try links.context.save()

    let stored = try #require(try links.storedLinks().first)
    #expect(stored.trackerKindRaw == "ownTasks")
    #expect(stored.key == footer.id.uuidString)
    #expect(stored.title == "Fix the footer")
    #expect(stored.trackerAccount == nil)
    #expect(stored.entry?.id == links.entry.id)
    #expect(stored.issue == footer.issue)
}

@Test(arguments: IssueOwnerKind.allCases)
func `with own tasks off a task is refused, its tasks and links stay, and on again lists them`(
    kind: IssueOwnerKind,
) async throws {
    let links = try StoredLinks()
    let project = links.setup.webShop
    let footer = try task("Fix the footer", of: project, in: links)
    try links.entry.link(footer.issue, from: nil)
    try links.context.save()
    let owner = try links.setup.owner(kind, on: project)

    project.usesOwnTasks = false
    try links.context.save()

    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(footer.issue, from: nil) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try footer.issue.checkLinkable(for: project) }
    #expect(footer.issue.linkable(for: project) == nil)
    #expect(project.ownTaskTracker == nil)
    #expect(try links.storedLinks().map(\.key) == [footer.id.uuidString])
    #expect(try ModelContext(links.container).fetchCount(FetchDescriptor<OwnTask>()) == 1)

    project.usesOwnTasks = true
    try owner.link(footer.issue, from: nil)
    #expect(try await project.ownTaskTracker?.myIssues() == [footer.issue])
}

@Test func `with no project a task is refused`() throws {
    let links = try StoredLinks()
    let footer = try task("Fix the footer", of: links.setup.webShop, in: links)
    let loose = try links.setup.owner(.entry, on: nil)

    #expect(throws: IssueLinkError.trackerKindMismatch) { try loose.link(footer.issue, from: nil) }
    #expect(footer.issue.linkable(for: nil) == nil)
}

@Test func `a project whose time is not tracked is offered no task, even with own tasks on`() throws {
    let links = try StoredLinks()
    let reading = Project(name: "Reading", workspace: links.setup.acme, isTimeTracked: false)
    links.context.insert(reading)
    let chapter = try task("Chapter three", of: reading, in: links)
    let entry = TimeEntry(workspace: links.setup.acme, start: nine, end: nil)
    links.context.insert(entry)
    entry.project = reading

    #expect(throws: IssueLinkError.notTimeTracked) { try entry.link(fitting: chapter.issue) }
    #expect(throws: IssueLinkError.notTimeTracked) { try chapter.issue.checkLinkable(for: reading) }
    #expect(entry.issueLink == nil)
}

// MARK: - Recent issues and Time review

@Test func `recent issues drop a task's link while own tasks are off and bring it back when they are on`() throws {
    let links = try StoredLinks()
    let project = links.setup.webShop
    let footer = try task("Fix the footer", of: project, in: links)
    let earlier = TimeEntry(workspace: links.setup.acme, start: nine.addingTimeInterval(-3600), end: nine)
    links.context.insert(earlier)
    try earlier.assign(project)
    try earlier.link(links.setup.acm412, from: links.setup.acmeJira)
    try links.entry.link(footer.issue, from: nil)

    #expect(project.recentIssues().map(\.key) == [footer.id.uuidString, "ACM-412"])
    project.usesOwnTasks = false
    #expect(project.recentIssues().map(\.key) == ["ACM-412"])
    project.usesOwnTasks = true
    #expect(project.recentIssues().map(\.key) == [footer.id.uuidString, "ACM-412"])
}

@Test func `the time review leaves a task's time out and keeps the rest, an unknown kind's time included`() throws {
    let desk = try ReviewDesk()
    desk.webShop.usesOwnTasks = true
    let footer = try OwnTaskRoster(context: desk.context).create(title: "Fix the footer", in: desk.webShop)
    try desk.entry(0, 30, on: issue412)
    try desk.entry(30, 50, on: footer.issue)
    try desk.entry(50, 60, on: nil)
    let unknown = try desk.entry(60, 70, on: DontBurnCore.Issue(trackerKind: nil, key: "ACM-777", title: ""))
    unknown.issueLink?.trackerKindRaw = "asana"
    try desk.context.save()

    let review = try desk.review()

    #expect(reviewLines(review) == ["Web shop ACM-412 30/0 → 30", "Web shop ACM-777 10/0 → 15", "Web shop - 10/0 → 15"])
    #expect(review.tracked == wholeMinutes(50))
    #expect(!review.rows.contains { $0.issue?.key == footer.id.uuidString })
}

@MainActor
@Test func `a Trello card's time on a project moved to Jira stays a row of another account, counted and never sent`(
) async throws {
    let desk = try ReviewDesk()
    desk.webShop.usesOwnTasks = true
    let footer = try OwnTaskRoster(context: desk.context).create(title: "Fix the footer", in: desk.webShop)
    desk.webShop.trackerAccount = desk.trello
    try desk.entry(0, 45, on: SampleData.trelloCards[0])
    desk.webShop.trackerAccount = desk.issues.jira
    try desk.entry(45, 105, on: issue412)
    try desk.entry(105, 125, on: footer.issue)
    let tracker = WorklogTracker()

    let review = try desk.review()
    try await desk.sendDay(through: tracker)

    #expect(stateLines(review) == ["#12 otherAccount -", "ACM-412 toSend add"])
    #expect(review.tracked == wholeMinutes(105))
    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines().map { $0.components(separatedBy: " ")[0] } == ["ACM-412"])
}

// MARK: - The choice on a project

@Test func `the Tracker menu shows the account with own tasks on or off, else own tasks, else none`() {
    let setup = IssueLinkSetup()
    let project = setup.mobileApp

    #expect(project.trackerChoice == .none)
    project.usesOwnTasks = true
    #expect(project.trackerChoice == .ownTasks)
    project.trackerAccount = setup.acmeJira
    #expect(project.trackerChoice == .account(setup.acmeJira.id))
    project.usesOwnTasks = false
    #expect(project.trackerChoice == .account(setup.acmeJira.id))
}

@Test(arguments: [false, true])
func `choosing none clears the account, its scope and own tasks`(ownTasks: Bool) {
    let setup = IssueLinkSetup()
    setup.webShop.usesOwnTasks = ownTasks

    setup.webShop.choose(.none, among: [setup.acmeJira, setup.globexJira])

    #expect(setup.webShop.trackerAccount == nil)
    #expect(setup.webShop.trackerScope == nil)
    #expect(!setup.webShop.usesOwnTasks)
    #expect(setup.webShop.trackerChoice == .none)
}

@Test(arguments: [false, true])
func `choosing own tasks clears the account and its scope and switches own tasks on`(ownTasks: Bool) {
    let setup = IssueLinkSetup()
    setup.webShop.usesOwnTasks = ownTasks

    setup.webShop.choose(.ownTasks, among: [setup.acmeJira, setup.globexJira])

    #expect(setup.webShop.trackerAccount == nil)
    #expect(setup.webShop.trackerScope == nil)
    #expect(setup.webShop.usesOwnTasks)
    #expect(setup.webShop.trackerChoice == .ownTasks)
}

@Test(arguments: [false, true])
func `an account leaves own tasks as they are, and only another account clears the scope`(ownTasks: Bool) {
    let setup = IssueLinkSetup()
    let accounts = [setup.acmeJira, setup.globexJira]
    setup.webShop.usesOwnTasks = ownTasks
    setup.mobileApp.usesOwnTasks = ownTasks

    setup.webShop.choose(.account(setup.acmeJira.id), among: accounts)
    #expect(setup.webShop.trackerScope == "ACM")
    #expect(setup.webShop.usesOwnTasks == ownTasks)

    setup.webShop.choose(.account(setup.globexJira.id), among: accounts)
    #expect(setup.webShop.trackerAccount === setup.globexJira)
    #expect(setup.webShop.trackerScope == nil)
    #expect(setup.webShop.usesOwnTasks == ownTasks)

    setup.mobileApp.choose(.account(setup.acmeJira.id), among: accounts)
    #expect(setup.mobileApp.trackerAccount === setup.acmeJira)
    #expect(setup.mobileApp.usesOwnTasks == ownTasks)
}

@Test func `from own tasks alone, choosing an account keeps own tasks on beside it`() {
    let setup = IssueLinkSetup()
    setup.mobileApp.choose(.ownTasks, among: [setup.acmeJira])

    setup.mobileApp.choose(.account(setup.acmeJira.id), among: [setup.acmeJira])

    #expect(setup.mobileApp.trackerAccount === setup.acmeJira)
    #expect(setup.mobileApp.usesOwnTasks)
    #expect(setup.mobileApp.trackerChoice == .account(setup.acmeJira.id))
}
