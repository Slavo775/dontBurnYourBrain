@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #272: the account of the Tasks app, and how a project works with it.

private let scopes = [TrackerScope(id: "acme-web", name: "Acme web")]

@Test func `connecting makes one account named after the app, and nothing goes to the Keychain`() throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)

    let account = try roster.connectTasksApp(at: acmeTasksAddress, scopes: scopes)
    let again = try roster.connectTasksApp(at: acmeTasksAddress, scopes: scopes)

    #expect(again.id == account.id)
    #expect(try accounts(in: container).count == 1)
    #expect(account.kind == .tasksApp)
    #expect(account.baseAddress == acmeTasksAddress)
    #expect(account.displayName == "Tasks app")
    #expect(secrets.log.isEmpty)
}

@Test func `a project there is shown by its name, and by its short name while the name is unknown or blank`() {
    let scopes = scopes + [TrackerScope(id: "side-project", name: " \n")]

    #expect(scopes.shownName(of: "acme-web") == "Acme web")
    #expect(scopes.shownName(of: "data-platform") == "data-platform")
    #expect(scopes.shownName(of: "side-project") == "side-project")
    #expect([TrackerScope]().shownName(of: "acme-web") == "acme-web")
}

@Test(arguments: ["", "https://acme.example", "tasks-app://", "tasks-app://a b", "3d7a90c2e15b4f68"])
func `an address that names no folder of tasks connects nothing`(address: String) throws {
    let container = try ModelStore.inMemory()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: InMemorySecrets())

    #expect(throws: TrackerAccountError.invalidSiteAddress) {
        try roster.connectTasksApp(at: address, scopes: scopes)
    }
    #expect(try accounts(in: container).isEmpty)
}

@Test func `connecting to other tasks moves the projects, and the links stay without an account`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let roster = TrackerAccountRoster(context: context, secrets: InMemorySecrets())
    let old = try roster.connectTasksApp(at: acmeTasksAddress, scopes: scopes)
    let acme = Workspace(name: "Acme", color: .teal, sortOrder: 0)
    context.insert(acme)
    let (web, app) = (Project(name: "Web shop", workspace: acme), Project(name: "Mobile app", workspace: acme))
    web.useTracker(old)
    web.trackerScope = "acme-web"
    app.useTracker(old)
    app.trackerScope = "acme-app"
    let entry = TimeEntry(workspace: acme, start: HookLine.start, end: HookLine.start.addingTimeInterval(600))
    try entry.assign(web)
    try entry.link(DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-1", title: "Fix the footer"), from: old)
    try context.save()

    let new = try roster.connectTasksApp(at: "tasks-app://0000000000000002", scopes: scopes)

    #expect(try accounts(in: container).map(\.baseAddress) == ["tasks-app://0000000000000002"])
    #expect([web, app].map(\.trackerAccount?.id) == [new.id, new.id])
    // The first has a project of that name there too, the second has none.
    #expect([web, app].map(\.trackerScope) == ["acme-web", nil])
    #expect(entry.issueLink?.trackerAccount == nil)
    #expect(entry.issueLink?.key == "T-1")
    #expect(entry.issueLink?.title == "Fix the footer")
}

@Test func `removing the account asks the Keychain nothing, and its projects lose their tracker`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let secrets = RecordingSecrets(refusesRemoval: true)
    let roster = TrackerAccountRoster(context: context, secrets: secrets)
    let account = try roster.connectTasksApp(at: acmeTasksAddress, scopes: scopes)
    let acme = Workspace(name: "Acme", color: .teal, sortOrder: 0)
    context.insert(acme)
    let web = Project(name: "Web shop", workspace: acme)
    web.useTracker(account)
    web.trackerScope = "acme-web"

    try roster.remove(account)

    #expect(secrets.log.isEmpty)
    #expect(try accounts(in: container).isEmpty)
    #expect(web.trackerAccount == nil)
    #expect(web.trackerScope == nil)
}

@Test func `an account's adapter reaches the program, and without one the app is not on this Mac`() async throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())
    let account = try roster.connectTasksApp(at: acmeTasksAddress, scopes: scopes)
    let app = StandInTasksApp()

    let tracker = try roster.tracker(
        for: account, scope: "globex-api", transport: TrelloStandInTransport(), clock: SkippingClock(), tasksApp: app,
    )

    #expect(try await tracker.myIssues().map(\.key) == ["T-5"])
    #expect(throws: TasksAppError.notInstalled) {
        try roster.tracker(for: account, scope: nil, transport: TrelloStandInTransport(), clock: SkippingClock())
    }
}

// MARK: - Choosing a task

@MainActor
private func picker(_ app: StandInTasksApp, current: DontBurnCore.Issue? = nil) throws -> IssuePicker {
    let tracker = try IssuePicker.Tracker(
        name: "Tasks app", kind: .tasksApp, adapter: .success(app.tracker(project: "acme-web")),
    )
    return IssuePicker(title: "Web shop", current: current, earlier: [], tracker: tracker, clock: SkippingClock())
}

@MainActor
@Test func `the picker lists the project's open tasks and finds one by a part of its title`() async throws {
    let picker = try picker(StandInTasksApp())

    await picker.loadAssigned()
    #expect(picker.rows.compactMap(\.taskKey) == ["T-2", "T-3", "T-1"])

    picker.text = "check"
    await picker.search()
    #expect(picker.rows.compactMap(\.taskKey) == ["T-4"])
}

@MainActor
@Test func `a typed number in small letters is offered first, with the title of its task`() async throws {
    let picker = try picker(StandInTasksApp())

    picker.text = "t-1"
    await picker.search()

    guard case let .use(issue)? = picker.selectedRow else {
        Testing.Issue.record("The number is not offered")
        return
    }
    #expect(issue.key == "T-1")
    #expect(issue.title == "Fix the footer")
}

@MainActor
@Test(arguments: ["ACM-412", "https://acme.example/browse/ACM-412"])
func `a ticket's key or address is searched for, never offered as a task`(typed: String) async throws {
    let app = StandInTasksApp()
    let picker = try picker(app)

    picker.text = typed
    await picker.search()

    #expect(app.operations == ["search"])
    #expect(app.calls.last?.arguments.query == typed)
    #expect(picker.rows == [.noMatch] || !picker.rows.contains { $0.isUse })
}

@MainActor
@Test func `the current task opens in the Tasks app`() throws {
    let current = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-1", title: "Fix the footer")
    let address = try #require(URL(string: "tasks-app://T-1"))

    #expect(try picker(StandInTasksApp(), current: current).rows.contains(.open(key: "T-1", address: address)))
}

private extension IssuePicker.Row {
    var taskKey: String? {
        guard case let .issue(issue) = self else { return nil }
        return issue.key
    }

    var isUse: Bool {
        guard case .use = self else { return false }
        return true
    }
}
