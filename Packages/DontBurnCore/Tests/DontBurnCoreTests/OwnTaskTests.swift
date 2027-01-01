@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #209: own tasks, a tracker that lives in the app. A task is made,
// changed, finished and reopened through the roster, and the project's
// tracker answers from its tasks while the project uses them.

/// Every task in the store of `links`, read through a new context, as after a restart, by title.
private func storedTasks(_ links: StoredLinks) throws -> [OwnTask] {
    try ModelContext(links.container).fetch(FetchDescriptor<OwnTask>(sortBy: [SortDescriptor(\.title)]))
}

// MARK: - Creating

@Test func `a new task is open, has an identifier of its own and keeps its fields trimmed`() throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)

    let task = try roster.create(
        title: "  Fix the\nfooter  ", reference: "  GLX-1234 ", note: "\n  First line\nSecond line  \n",
        in: links.setup.mobileApp,
    )

    let stored = try #require(try storedTasks(links).first)
    #expect(stored.id == task.id)
    #expect(stored.title == "Fix the footer")
    #expect(stored.reference == "GLX-1234")
    #expect(stored.note == "First line\nSecond line")
    #expect(stored.state == .open)
    #expect(stored.project?.id == links.setup.mobileApp.id)
    #expect(stored.project?.workspace?.name == "Acme")
}

@Test(arguments: ["", "   ", "\n \n"])
func `a blank reference is none and a blank note is empty`(blank: String) throws {
    let links = try StoredLinks()

    let task = try OwnTaskRoster(context: links.context).create(
        title: "Release checklist", reference: blank, note: blank, in: links.setup.webShop,
    )

    #expect(task.reference == nil)
    #expect(task.note == "")
}

@Test(arguments: ["", "   ", "\n\t\n"])
func `a blank title is refused and adds no task`(title: String) throws {
    let links = try StoredLinks()

    #expect(throws: OwnTaskError.emptyTitle) {
        try OwnTaskRoster(context: links.context).create(title: title, in: links.setup.webShop)
    }

    #expect(try storedTasks(links).isEmpty)
    #expect(links.setup.webShop.ownTasks?.isEmpty != false)
}

@Test func `two tasks of the same title, as two devices may make, are two tasks with two identifiers`() throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    links.setup.webShop.usesOwnTasks = true

    let first = try roster.create(title: "Release checklist", in: links.setup.webShop)
    let second = try roster.create(title: "Release checklist", in: links.setup.webShop)

    #expect(first.id != second.id)
    #expect(try storedTasks(links).count == 2)
    #expect(links.setup.webShop.ownTasks?.count == 2)
}

// MARK: - Editing, finishing and reopening

@Test func `editing a task changes its fields, and a blank title changes nothing`() throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    let task = try roster.create(title: "Fix the footer", reference: "GLX-1234", note: "Old", in: links.setup.webShop)

    try roster.edit(task, title: " Fix the header ", reference: " ", note: "New\nlines")
    #expect(throws: OwnTaskError.emptyTitle) {
        try roster.edit(task, title: " ", reference: "GLX-1", note: "Lost")
    }

    let stored = try #require(try storedTasks(links).first)
    #expect(stored.title == "Fix the header")
    #expect(stored.reference == nil)
    #expect(stored.note == "New\nlines")
    #expect(stored.id == task.id)
}

@Test func `a link made before an edit keeps its snapshot, and looking the task up gives its current fields`(
) async throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    links.setup.webShop.usesOwnTasks = true
    let task = try roster.create(title: "Fix the footer", in: links.setup.webShop)
    try links.entry.link(task.issue, from: nil)

    try roster.edit(task, title: "Fix the header", reference: "", note: "")

    #expect(links.entry.issueLink?.title == "Fix the footer")
    let tracker = try #require(links.setup.webShop.ownTaskTracker)
    #expect(try await tracker.issue(for: task.id.uuidString)?.title == "Fix the header")
}

@Test func `a finished task leaves the list, search and lookup still find it, and reopening lists it again`(
) async throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    let project = links.setup.webShop
    project.usesOwnTasks = true
    let footer = try roster.create(title: "Fix the footer", in: project)
    try roster.create(title: "Release checklist", in: project)

    try roster.mark(footer, as: .done)
    let finished = try #require(project.ownTaskTracker)

    #expect(try storedTasks(links).first { $0.id == footer.id }?.state == .done)
    #expect(try await finished.myIssues().map(\.title) == ["Release checklist"])
    #expect(try await finished.search("footer").map(\.key) == [footer.id.uuidString])
    #expect(try await finished.issue(for: footer.id.uuidString)?.title == "Fix the footer")

    try roster.mark(footer, as: .open)
    let reopened = try #require(project.ownTaskTracker)
    #expect(try await reopened.myIssues().map(\.title) == ["Fix the footer", "Release checklist"])
}

@Test func `a stored state this build does not know reads as open`() throws {
    let links = try StoredLinks()
    let task = try OwnTaskRoster(context: links.context).create(title: "Fix the footer", in: links.setup.webShop)

    task.stateRaw = "archived"

    #expect(task.state == .open)
}

// MARK: - The task as an issue

@Test func `a task links as an issue of its own kind, keyed by its identifier, with its title`() throws {
    let links = try StoredLinks()
    let task = try OwnTaskRoster(context: links.context).create(
        title: "Fix the footer", reference: "GLX-1234", in: links.setup.webShop,
    )

    let issue = task.issue

    #expect(issue.trackerKind == .ownTasks)
    #expect(issue.key == task.id.uuidString)
    #expect(issue.title == "Fix the footer")
    #expect(issue.webAddress == nil)
}

@Test(arguments: [
    ("https://acme.example/tickets/1234", "https://acme.example/tickets/1234"),
    ("HTTPS://acme.example/a", "https://acme.example/a"),
    ("http://acme.example/tickets/1234", nil),
    ("https://dev:secret\(atSign)acme.example/1", nil),
    ("ftp://acme.example/1", nil),
    ("GLX-1234", nil),
    ("acme.example/tickets/1234", nil),
] as [(String, String?)])
func `only an https reference becomes the task's web address`(reference: String, address: String?) throws {
    let links = try StoredLinks()
    let task = try OwnTaskRoster(context: links.context).create(
        title: "Fix the footer", reference: reference, in: links.setup.webShop,
    )

    #expect(task.reference == reference)
    #expect(task.issue.webAddress?.absoluteString.lowercased() == address?.lowercased())
}

// MARK: - The tracker

@Test func `own tasks can list, search, look up, link time and create, and keep no time and list no scopes`() {
    let tracker = OwnTaskTracker(tasks: [])

    #expect(TrackerKind.ownTasks.capabilities == [.listMyIssues, .search, .lookUp, .linkTime, .createAndEdit])
    #expect(tracker.capabilities == TrackerKind.ownTasks.capabilities)
    #expect(!TrackerKind.jira.capabilities.contains(.createAndEdit))
    #expect(!TrackerKind.trello.capabilities.contains(.createAndEdit))
}

@Test func `every tracker but own tasks has accounts, so only they can be added`() {
    #expect(TrackerKind.allCases.filter(\.hasAccounts) == [.jira, .trello, .tasksApp])
}

@Test func `the tracker needs no sign-in, and its scopes and worklogs are unsupported`() async throws {
    let tracker = OwnTaskTracker(tasks: [])
    let draft = WorklogDraft(seconds: 60, start: nine, timeZone: prague.timeZone, comment: "")

    try await tracker.checkSignIn()
    await #expect(throws: IssueTrackerError.unsupported(.listScopes)) { try await tracker.scopes() }
    await #expect(throws: IssueTrackerError.unsupported(.keepTime)) { try await tracker.addWorklog(draft, to: "x") }
    await #expect(throws: IssueTrackerError.unsupported(.keepTime)) { try await tracker.worklog("1", on: "x") }
    await #expect(throws: IssueTrackerError.unsupported(.keepTime)) { try await tracker.removeWorklog("1", from: "x") }
}

@Test func `the tracker lists a project's open tasks by title, and none of another project`() async throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    links.setup.webShop.usesOwnTasks = true
    links.setup.mobileApp.usesOwnTasks = true
    try roster.create(title: "release checklist", in: links.setup.webShop)
    try roster.create(title: "Fix the footer", in: links.setup.webShop)
    try roster.create(title: "App store screenshots", in: links.setup.mobileApp)

    let webShop = try #require(links.setup.webShop.ownTaskTracker)

    #expect(try await webShop.myIssues().map(\.title) == ["Fix the footer", "release checklist"])
    #expect(try await webShop.search("screenshots").isEmpty)
}

@Test func `search matches a title or a reference in any case, and blank text matches nothing`() async throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    links.setup.webShop.usesOwnTasks = true
    let footer = try roster.create(title: "Fix the footer", reference: "GLX-1234", in: links.setup.webShop)
    let header = try roster.create(title: "Fix the header", in: links.setup.webShop)
    let tracker = try #require(links.setup.webShop.ownTaskTracker)

    #expect(try await tracker.search("glx-12").map(\.key) == [footer.id.uuidString])
    #expect(try await tracker.search(" FIX ").map(\.key) == [footer.id.uuidString, header.id.uuidString])
    #expect(try await tracker.search("  ").isEmpty)
    #expect(try await tracker.search("checkout").isEmpty)
}

@Test func `lookup finds a task by its identifier in any case, and nothing by its title or reference`() async throws {
    let links = try StoredLinks()
    links.setup.webShop.usesOwnTasks = true
    let task = try OwnTaskRoster(context: links.context).create(
        title: "Fix the footer", reference: "GLX-1234", in: links.setup.webShop,
    )
    let tracker = try #require(links.setup.webShop.ownTaskTracker)

    #expect(try await tracker.issue(for: " \(task.id.uuidString.lowercased()) ") == task.issue)
    #expect(tracker.canLookUp(task.id.uuidString))
    #expect(try await tracker.issue(for: UUID().uuidString) == nil)
    for reference in ["GLX-1234", "Fix the footer", "ACM-412"] {
        #expect(!tracker.canLookUp(reference))
        #expect(try await tracker.issue(for: reference) == nil)
    }
}

// MARK: - Removing

@Test func `removing a workspace removes its projects' tasks, and another workspace's stay`() throws {
    let links = try StoredLinks()
    let roster = OwnTaskRoster(context: links.context)
    let globex = Workspace(name: "Globex", color: .indigo, sortOrder: 1)
    let dataPlatform = Project(name: "Data platform", workspace: globex)
    links.context.insert(globex)
    links.context.insert(dataPlatform)
    try roster.create(title: "Fix the footer", in: links.setup.webShop)
    try roster.create(title: "App store screenshots", in: links.setup.mobileApp)
    try roster.create(title: "Nightly import", in: dataPlatform)

    links.context.delete(links.setup.acme)
    try links.context.save()

    #expect(try storedTasks(links).map(\.title) == ["Nightly import"])
}
