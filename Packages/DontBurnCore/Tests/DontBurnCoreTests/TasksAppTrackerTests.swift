@testable import DontBurnCore
import Foundation
import Testing

// Card #272: the Tasks app as a tracker. The program is a stand-in in memory,
// so no test starts a process or looks for the app.

// MARK: - Numbers and addresses

@Test(arguments: [("T-42", "T-42"), ("t-2", "T-2"), (" t-7\n", "T-7"), ("T-123456789", "T-123456789")])
func `a task's number is read in any case and without the space around it`(typed: String, key: String) {
    #expect(TasksApp.key(in: typed) == key)
}

@Test(arguments: ["", "42", "#42", "T42", "T-", "T-0", "T-042", "T-1234567890", "ACM-412", "T-4 2", "T-4/..", "xT-4"])
func `nothing else is a task's number`(typed: String) {
    #expect(TasksApp.key(in: typed) == nil)
    #expect(TasksApp.address(ofTask: typed) == nil)
}

@Test func `a task opens in the Tasks app, and every other issue in the browser`() {
    let task = DontBurnCore.Issue(trackerKind: .tasksApp, key: "T-42", title: "Fix the footer")
    let typed = DontBurnCore.Issue(trackerKind: nil, key: "T-42", title: "")
    let wrong = DontBurnCore.Issue(trackerKind: .tasksApp, key: "ACM-412", title: "")

    #expect(task.openAddress?.absoluteString == "tasks-app://T-42")
    #expect(task.openAddress.map(TasksApp.isTaskAddress) == true)
    #expect(typed.openAddress == nil)
    #expect(wrong.openAddress == nil)
    #expect(SampleData.issues[0].openAddress == SampleData.issues[0].browserAddress)
    #expect(SampleData.issues[0].openAddress.map(TasksApp.isTaskAddress) == false)
    // A session's ticket in a project on the Tasks app takes that project's kind, and still has its page.
    let address = SampleData.issues[0].webAddress
    let ticket = DontBurnCore.Issue(trackerKind: .tasksApp, key: "ACM-412", title: "", webAddress: address)
    #expect(ticket.openAddress == address)
}

@Test func `a build that knows no Tasks app takes its account's address for no site`() {
    // Such a build reads the unknown kind as Jira.
    #expect(JiraSite.address(from: acmeTasksAddress) == nil)
}

@Test(arguments: ["", "9f2c/..", "9f2c 41", String(repeating: "a", count: 65)])
func `a folder's name that is not plain letters and digits makes no address`(folder: String) {
    #expect(TasksApp.address(ofFolder: folder) == nil)
    #expect(throws: TrackerAccountError.invalidSiteAddress) {
        try TasksAppTracker(address: "tasks-app://\(folder)", project: nil, program: StandInTasksApp())
    }
}

// MARK: - Reading

@Test func `the Tasks app lists, searches, looks up, lists its projects and links time`() throws {
    let tracker: any IssueTracking = try StandInTasksApp().tracker()

    #expect(tracker.capabilities == TrackerKind.tasksApp.capabilities)
    #expect(tracker.capabilities.isSuperset(of: [.listMyIssues, .search, .lookUp, .linkTime, .listScopes]))
}

@Test func `the open tasks of a project come in progress first, then in review, then to do`() async throws {
    let app = StandInTasksApp()

    let issues = try await app.tracker(project: "acme-web").myIssues()

    #expect(issues.map(\.key) == ["T-2", "T-3", "T-1"])
    #expect(issues.map(\.title) == [
        "Update the prices", "Order history shows the wrong currency", "Fix the footer",
    ])
    #expect(issues.allSatisfy { $0.trackerKind == .tasksApp && $0.webAddress == nil })
    #expect(app.calls.last?.arguments.open == true)
}

@Test func `without a project, listing and search span all of them`() async throws {
    let tracker = try StandInTasksApp().tracker()

    #expect(try await tracker.myIssues().map(\.key) == ["T-2", "T-3", "T-1", "T-5"])
    #expect(try await tracker.search("import").map(\.key) == ["T-5"])
}

@Test func `a search finds closed tasks too, in the project alone, and a blank one asks nothing`() async throws {
    let app = StandInTasksApp()
    let tracker = try app.tracker(project: "acme-web")

    #expect(try await tracker.search(" checkout ").map(\.key) == ["T-4"])
    #expect(try await tracker.search("import").isEmpty)
    let asked = app.calls.count
    #expect(try await tracker.search("  \n").isEmpty)
    #expect(app.calls.count == asked)
}

@Test func `a task is looked up by its number in any project, and only a number is asked about`() async throws {
    let app = StandInTasksApp()
    let tracker = try app.tracker(project: "acme-web")

    #expect(try await tracker.issue(for: "t-5")?.title == "Nightly import fails")
    #expect(try await tracker.issue(for: "T-99") == nil)
    #expect(tracker.canLookUp("t-99"))
    let asked = app.calls.count
    #expect(try await tracker.issue(for: "ACM-412") == nil)
    #expect(try await tracker.issue(for: "../..") == nil)
    #expect(!tracker.canLookUp("ACM-412"))
    #expect(app.calls.count == asked)
}

@Test func `the scopes are its projects by name, kept by their short name`() async throws {
    let app = StandInTasksApp()
    app.change { $0.projects.insert(StandInProject(slug: "personal", name: "Personal"), at: 0) }

    let scopes = try await app.tracker().scopes()

    #expect(scopes.map(\.name) == ["Acme web", "Globex API", "Personal"])
    #expect(scopes.map(\.id) == ["acme-web", "globex-api", "personal"])
    #expect(!TrackerKind.tasksApp.hasReadableScopeIDs)

    // As long as the app lets one be, in an alphabet of three bytes a letter.
    let long = String(repeating: "あ", count: 60)
    app.change { $0.projects = [StandInProject(slug: long, name: "Long")] }
    #expect(try await app.tracker().scopes().map(\.id) == [long])
}

@Test func `a session's number gets the title of its task`() async throws {
    let tracker = try StandInTasksApp().tracker()

    let answer = await SessionIssue(key: "T-1", origin: .agent).lookedUp(in: tracker)
    let gone = await SessionIssue(key: "T-99", origin: .agent).lookedUp(in: tracker)
    let ticket = await SessionIssue(key: "ACM-412", origin: .agent).lookedUp(in: tracker)

    #expect(answer?.title == "Fix the footer")
    #expect(gone?.isNotFound == true)
    // Whether a task was made for the ticket cannot be told, so it is not marked.
    #expect(ticket == nil)
}

// MARK: - Whose tasks they are

@Test func `the tasks of another folder are never read`() async throws {
    let app = StandInTasksApp()
    let tracker = try app.tracker()
    app.change { $0.folder = "0000000000000001" }

    await #expect(throws: TasksAppError.otherTasks) { try await tracker.checkSignIn() }
    await #expect(throws: TasksAppError.otherTasks) { try await tracker.myIssues() }
    await #expect(throws: TasksAppError.otherTasks) { try await tracker.search("footer") }
    await #expect(throws: TasksAppError.otherTasks) { try await tracker.issue(for: "T-1") }
    await #expect(throws: TasksAppError.otherTasks) { try await tracker.scopes() }
    #expect(app.operations.isEmpty)
}

@Test func `an account's address names the folder the program works with`() async throws {
    #expect(try await TasksAppTracker.address(through: StandInTasksApp()) == acmeTasksAddress)
}

// MARK: - What goes wrong

@Test func `an app the owner switched off there is told so`() async {
    let app = StandInTasksApp()
    app.change { $0.isAllowed = false }

    await #expect(throws: TasksAppError.disconnected) { try await app.tracker().checkSignIn() }
    await #expect(throws: TasksAppError.disconnected) { try await TasksAppTracker.address(through: app) }
}

@Test(arguments: [
    ("busy", IssueTrackerError.busy as any Error), ("missing", IssueTrackerError.notFound),
    ("disconnected", TasksAppError.disconnected), ("broken", TasksAppError.broken),
    ("refused", IssueTrackerError.unexpectedResponse), ("failed", IssueTrackerError.unexpectedResponse),
    ("invalid", IssueTrackerError.refused), ("length", IssueTrackerError.refused),
    ("something new", IssueTrackerError.unexpectedResponse),
])
func `each code has its own error`(code: String, expected: any Error) async throws {
    let app = ScriptedTasksApp.afterHello { _, id in
        #"{"id":\#(id),"ok":false,"code":"\#(code)","error":"There is no task ACM"}"#
    }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    let error = await #expect(throws: (any Error).self) { try await tracker.myIssues() }

    #expect(error.map { "\($0)" } == "\(expected)")
}

@Test(arguments: [
    "", "T-1", "[]", "{}", #"{"id":1}"#, #"{"id":-1,"ok":true,"result":{"tasks":[]}}"#,
    #"{"id":ID,"ok":true}"#, #"{"id":ID,"ok":true,"result":{"tasks":7}}"#, #"{"id":ID,"ok":true,"result":[]}"#,
])
func `an answer that is not JSON, has another shape or answers another call is refused`(answer: String) async throws {
    let app = ScriptedTasksApp.afterHello { _, id in answer.replacing("ID", with: "\(id)") }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.myIssues() }
}

@Test func `an answer longer than 4 MB is refused`() async throws {
    let app = ScriptedTasksApp.afterHello { _, id in
        #"{"id":\#(id),"ok":true,"result":{"tasks":[]}}"# + String(repeating: " ", count: TasksApp.answerLimit)
    }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.myIssues() }
}

@Test func `a task or a project of the wrong shape drops only itself`() async throws {
    let app = ScriptedTasksApp.afterHello { operation, id in
        operation == "list" ? """
        {"id":\(id),"ok":true,"result":{"tasks":[{"id":"T-1","title":"Kept","status":"todo"},{"id":"T-2"},7,\
        {"id":"nonsense","title":"No number","status":"todo"},{"id":"T-3","title":"Unknown state","status":"new"}]}}
        """ : """
        {"id":\(id),"ok":true,"result":{"projects":[{"slug":"acme-web","name":"Acme web"},{"slug":"a b","name":"No"},\
        {"slug":"","name":"Empty"},{"name":"None"}]}}
        """
    }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    #expect(try await tracker.myIssues().map(\.key) == ["T-1"])
    #expect(try await tracker.scopes().map(\.id) == ["acme-web"])
}

@Test func `a newer kind of calls is refused before anything else is asked`() async throws {
    let app = ScriptedTasksApp { _, id in helloAnswer(id, api: 2) }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.myIssues() }
    #expect(app.calls == ["hello"])
}

@Test func `a read without an answer changed nothing, so the app counts as unreachable`() async throws {
    let app = ScriptedTasksApp.afterHello { _, _ in throw IssueTrackerError.noAnswer }
    let tracker = try TasksAppTracker(address: acmeTasksAddress, project: nil, program: app)

    await #expect(throws: IssueTrackerError.unreachable) { try await tracker.myIssues() }
}
