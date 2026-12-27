import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #258: an event of a busy session finds its project without reading a store.
@MainActor
struct SessionProjectsTests {
    /// What was asked of the stores, in order.
    @MainActor
    final class Asked {
        var folders: [String] = []
        var projects: [UUID] = []
        /// What the next answer throws, or `nil` for an answer.
        var failure: CocoaError?
    }

    private let synced: ModelContainer
    private let local: ModelContainer
    private let webShop: Project
    private let asked = Asked()
    private let projects: SessionProjects

    /// Every test's stores, kept for the whole run, as SwiftData resets the
    /// models of a container that is gone.
    private static var keptStores: [ModelContainer] = []

    /// A session anywhere under `/code/acme-web` is in Web shop, which keeps time without an issue.
    init() throws {
        synced = try ModelStore.inMemory()
        local = try ModelStore.localInMemory()
        Self.keptStores += [synced, local]
        webShop = Project(name: "Web shop", workspace: Workspace(name: "Acme", color: .teal))
        synced.mainContext.insert(webShop)
        try synced.mainContext.save()
        let (asked, id) = (asked, webShop.id)
        projects = SessionProjects(stores: (synced.mainContext, local.mainContext)) { session in
            asked.folders.append(session.folder)
            if let failure = asked.failure {
                throw failure
            }
            return session.folder.hasPrefix("/code/acme-web") ? id : nil
        } keepsTimeWithoutIssue: { project in
            asked.projects.append(project)
            return project == id
        }
    }

    /// The session `id` in `folder`.
    private func session(_ id: String, in folder: String = "/code/acme-web") throws -> AgentSession {
        var store = SessionStore()
        try store.apply(HookEvent.decode(JSONSerialization.data(withJSONObject: [
            "hook_event_name": "SessionStart", "session_id": id, "cwd": folder, "claude_pid": 30001,
        ])), at: Date(timeIntervalSince1970: 1_768_466_490))
        return try #require(store.sessions.first)
    }

    @Test func `a burst of events asks once for each session and folder, also for one in no project`() throws {
        let acme = try session("00000000-0000-4000-8000-000000000001")
        let other = try session("00000000-0000-4000-8000-000000000002", in: "/code/elsewhere")

        for _ in 0 ..< 1000 {
            #expect(projects.project(of: acme) == webShop.id)
            #expect(projects.project(of: other) == nil)
            #expect(projects.keepsTimeWithoutIssue(webShop.id))
        }

        #expect(asked.folders == ["/code/acme-web", "/code/elsewhere"])
        #expect(asked.projects == [webShop.id])
        // The session goes on in another folder.
        #expect(try projects.project(of: session("00000000-0000-4000-8000-000000000002")) == webShop.id)
        #expect(asked.folders.count == 3)
    }

    @Test func `a saved project, workspace, account or folder is asked about again`() throws {
        let acme = try session("00000000-0000-4000-8000-000000000001")
        let workspace = Workspace(name: "Globex", color: .orange)
        let account = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
        let saves: [() throws -> Void] = [
            { webShop.name = "Web shop 2"; try synced.mainContext.save() },
            { synced.mainContext.insert(workspace); try synced.mainContext.save() },
            { synced.mainContext.insert(account); try synced.mainContext.save() },
            {
                local.mainContext.insert(ProjectFolder(projectID: webShop.id, path: "/code/acme-web"))
                try local.mainContext.save()
            },
        ]
        for (number, save) in saves.enumerated() {
            _ = projects.project(of: acme)
            _ = projects.keepsTimeWithoutIssue(webShop.id)
            #expect(asked.folders.count == number + 1)
            #expect(asked.projects.count == number + 1)
            try save()
        }
        _ = projects.project(of: acme)
        #expect(asked.folders.count == saves.count + 1)
    }

    @Test func `a save that touches no project asks nothing again`() throws {
        let acme = try session("00000000-0000-4000-8000-000000000001")
        _ = projects.project(of: acme)

        let start = Date(timeIntervalSince1970: 1_768_466_490)
        synced.mainContext.insert(TimeEntry(workspace: nil, start: start, end: start.addingTimeInterval(60)))
        try synced.mainContext.save()
        _ = projects.project(of: acme)

        #expect(asked.folders.count == 1)
    }

    @Test func `a store that could not be read is asked again at the next event`() throws {
        let acme = try session("00000000-0000-4000-8000-000000000001")
        asked.failure = CocoaError(.fileReadUnknown)
        #expect(projects.project(of: acme) == nil)

        asked.failure = nil

        #expect(projects.project(of: acme) == webShop.id)
        #expect(asked.folders.count == 2)
    }
}
