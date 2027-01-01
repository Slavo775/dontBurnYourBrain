import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

// Card #272: when Settings offers the Tasks app, and what connecting it asks.

/// The Tasks app as the connections see it: there or not, with a program that
/// answers what connecting asks. It keeps the names of the calls.
private final class FakeTasksApp: TasksAppReaching {
    let isInstalled: Bool
    private let folder: String
    private let log = Mutex<[String]>([])

    init(isInstalled: Bool = true, folder: String = "3d7a90c2e15b4f68") {
        self.isInstalled = isInstalled
        self.folder = folder
    }

    var calls: [String] {
        log.withLock { $0 }
    }

    func answer(to call: Data) async throws -> Data {
        let call = try #require(JSONSerialization.jsonObject(with: call) as? [String: Any])
        let (id, name) = try (#require(call["id"] as? Int), #require(call["op"] as? String))
        log.withLock { $0.append(name) }
        let result = name == "hello"
            ? #"{"app":"Tasks","version":"0.4.0","api":1,"folder":"\#(folder)","allowed":true}"#
            : #"{"projects":[{"slug":"acme-web","name":"Acme web"}]}"#
        return Data(#"{"id":\#(id),"ok":true,"result":\#(result)}"#.utf8)
    }
}

@MainActor
struct TasksAppConnectionTests {
    /// Kept for the whole test: SwiftData resets the models of a container that is gone.
    private let container: ModelContainer

    init() throws {
        container = try ModelStore.inMemory()
    }

    private func connections(_ app: FakeTasksApp?, isSample: Bool = false) -> TrackerConnections {
        TrackerConnections(secrets: InMemorySecrets(), samples: isSample ? SampleTrackers() : nil, tasksApp: app)
    }

    @Test func `the Tasks app is offered in Settings only while it is on this Mac and not connected`() async throws {
        let app = FakeTasksApp()
        let connections = connections(app)

        #expect(connections.newAccountKinds(beside: []) == [.jira, .trello, .tasksApp])
        #expect(app.calls.isEmpty)
        let account = try await connections.connectTasksApp(in: container.mainContext)
        #expect(connections.newAccountKinds(beside: [account]) == [.jira, .trello])
        #expect(self.connections(FakeTasksApp(isInstalled: false)).newAccountKinds(beside: []) == [.jira, .trello])
        #expect(self.connections(nil).newAccountKinds(beside: []) == [.jira, .trello])
    }

    @Test func `connecting only reads, and a second time with other tasks replaces the account`() async throws {
        let app = FakeTasksApp()

        let first = try await connections(app).connectTasksApp(in: container.mainContext)
        let address = first.baseAddress
        let other = try await connections(FakeTasksApp(folder: "0000000000000002"))
            .connectTasksApp(in: container.mainContext)

        #expect(Set(app.calls) == ["hello", "projects"])
        #expect(address == "tasks-app://3d7a90c2e15b4f68")
        #expect(other.baseAddress == "tasks-app://0000000000000002")
        #expect(try container.mainContext.fetchCount(FetchDescriptor<TrackerAccount>()) == 1)
    }

    @Test func `an account whose app is gone says so, and keeps its links`() throws {
        let context = container.mainContext
        let account = try connections(nil).roster(context)
            .connectTasksApp(at: "tasks-app://3d7a90c2e15b4f68", scopes: [])

        #expect(throws: TasksAppError.notInstalled) { try connections(nil).tracker(for: account, in: context) }
        #expect(TasksAppError.notInstalled.trackerMessage(for: .tasksApp).contains("not on this Mac"))
    }

    @Test func `with the sample data the Tasks app is a made-up one that starts no program`() async throws {
        let connections = connections(nil, isSample: true)

        let account = try await connections.connectTasksApp(in: container.mainContext)
        let tracker = try connections.tracker(for: account, in: container.mainContext)

        #expect(try await tracker.scopes() == SampleData.tasksAppProjects)
        #expect(try await tracker.myIssues() == SampleData.tasksAppTasks)
    }

    @Test func `the Dev build's folder of made-up tasks takes the sample's place`() async throws {
        let app = FakeTasksApp()
        let connections = connections(app, isSample: true)

        let account = try await connections.connectTasksApp(in: container.mainContext)
        let tracker = try connections.tracker(for: account, in: container.mainContext)

        #expect(try await tracker.scopes().map(\.id) == ["acme-web"])
        #expect(app.calls.contains("projects"))
    }

    @Test func `each reason has words of its own that name no site and no sign-in`() {
        let reasons: [any Error] = [
            TasksAppError.notInstalled, TasksAppError.tooOld, TasksAppError.needsNode, TasksAppError.disconnected,
            TasksAppError.otherTasks, TasksAppError.broken, IssueTrackerError.unreachable, IssueTrackerError.busy,
            IssueTrackerError.notFound, IssueTrackerError.noAnswer, IssueTrackerError.unexpectedResponse,
        ]

        let words = reasons.map { $0.trackerMessage(for: .tasksApp) }

        #expect(Set(words).count == reasons.count)
        #expect(!words.contains { $0.contains("site") || $0.contains("token") || $0.contains("Keychain") })
    }
}
