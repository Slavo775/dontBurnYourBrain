import Foundation

/// The Tasks app, reached through its program for other apps.
///
/// It lists the open tasks of one of its projects, searches its tasks, looks
/// one up by its number, and lists its projects as its scopes. Without a
/// project, listing and search span all of them. It keeps no time.
///
/// Before each call the program says whose tasks it works with. When they are
/// not the ones the account was connected to, as on another Mac, where `T-42`
/// is another task, nothing else is asked.
public struct TasksAppTracker: IssueTracking {
    /// The most tasks ``myIssues()`` gives, so a picker's list stays short.
    static let listLimit = 100
    /// The most tasks that are read to choose those from.
    static let readLimit = 1000
    /// The states of an open task, in the order they are listed.
    static let openStates = ["doing", "review", "todo"]

    /// What the Tasks app can do here.
    public let capabilities = TrackerKind.tasksApp.capabilities

    private let folder: String
    private let project: String?
    private let client: TasksAppClient

    /// The tasks an account's `address` names, reached through `program`, in
    /// `project`, one of the app's own by its short name, or in all with
    /// `nil`. Throws ``TrackerAccountError/invalidSiteAddress`` when the
    /// address names no folder of tasks.
    public init(address: String, project: String?, program: any TasksAppCalling) throws(TrackerAccountError) {
        guard let folder = TasksApp.folder(inAddress: address) else { throw .invalidSiteAddress }
        self.folder = folder
        self.project = project
        client = TasksAppClient(program: program)
    }

    /// The address for an account of the tasks that `program` works with now.
    public static func address(through program: any TasksAppCalling) async throws -> String {
        guard let address = try await TasksApp.address(ofFolder: TasksAppClient(program: program).hello().folder)
        else { throw IssueTrackerError.unexpectedResponse }
        return address
    }

    /// Checks that the program works, that the owner lets this app in, and
    /// that its tasks are the account's.
    public func checkSignIn() async throws {
        _ = try await connected()
    }

    /// The app's projects, by name.
    public func scopes() async throws -> [TrackerScope] {
        let found: ProjectList = try await connected().call(.projects)
        return found.projects.compactMap(\.value)
            // The app keeps at most 60 letters, of any alphabet.
            .filter { !$0.slug.isEmpty && $0.slug.utf8.count <= 240 && !$0.slug.holdsSpaceOrControl }
            .map { TrackerScope(id: $0.slug, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The open tasks of the project: those in progress, then in review, then
    /// to do, each the last changed first.
    public func myIssues() async throws -> [Issue] {
        let found: TaskList = try await connected().call(
            .list, ListArguments(project: project, open: true, limit: Self.readLimit),
        )
        let tasks = found.tasks.compactMap(\.value)
        let ordered = Self.openStates.flatMap { state in tasks.filter { $0.status == state } }
        return Array(ordered.compactMap(\.issue).prefix(Self.listLimit))
    }

    /// The tasks of the project that match `text` as the app searches, open
    /// and closed, best first. Blank text finds none and asks nothing.
    public func search(_ text: String) async throws -> [Issue] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let found: SearchResult = try await connected().call(
            .search, SearchArguments(query: String(text.prefix(TasksApp.searchLimit)), project: project, limit: 50),
        )
        return found.hits.compactMap(\.value?.issue)
    }

    /// The task whose number is `reference`, such as `T-42`, in any project.
    /// Anything else finds none and asks nothing.
    public func issue(for reference: String) async throws -> Issue? {
        guard let key = TasksApp.key(in: reference) else { return nil }
        do {
            let found: TaskAnswer = try await connected().call(.get, TaskArguments(id: key))
            return found.task.issue
        } catch IssueTrackerError.notFound {
            return nil
        }
    }

    /// Whether `reference` is a task's number. Whether anything else, such as
    /// a ticket's key, names a task cannot be told.
    public func canLookUp(_ reference: String) -> Bool {
        TasksApp.key(in: reference) != nil
    }

    // MARK: - Private

    /// The program's calls, once it said that it works with the account's tasks.
    private func connected() async throws -> TasksAppClient {
        guard try await client.hello().folder == folder else { throw TasksAppError.otherTasks }
        return client
    }
}

// What the app sends with a call and reads of an answer. Every other field is left out.

private struct ListArguments: Encodable {
    let project: String?
    let open: Bool
    let limit: Int
}

private struct SearchArguments: Encodable {
    let query: String
    let project: String?
    let limit: Int
}

private struct TaskArguments: Encodable {
    let id: String
}

private struct ProjectList: Decodable {
    let projects: [Lossy<ProjectRecord>]
}

/// One of the app's projects.
private struct ProjectRecord: Decodable {
    let slug: String
    let name: String
}

private struct TaskList: Decodable {
    let tasks: [Lossy<TaskRecord>]
}

private struct SearchResult: Decodable {
    let hits: [Lossy<TaskRecord>]
}

private struct TaskAnswer: Decodable {
    let task: TaskRecord
}

/// One task.
private struct TaskRecord: Decodable {
    let id: String
    let title: String
    let status: String?

    /// The task as an issue, or `nil` when its number is not one. It has no
    /// web address: ``Issue/openAddress`` follows from its number.
    var issue: Issue? {
        TasksApp.key(in: id).map { Issue(trackerKind: .tasksApp, key: $0, title: title) }
    }
}
