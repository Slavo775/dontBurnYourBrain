import Foundation

/// The Tasks app, reached through its program for other apps.
///
/// It lists the open tasks of one of its projects, or of all of them for the
/// command bar, searches its tasks, looks one up by its number, creates one,
/// and lists its projects as its scopes. Without a project, listing and
/// search span all of them. It keeps the owner's hours.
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
        return found.projects.compactMap(\.value?.scope)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The open tasks of the project: those in progress, then in review, then
    /// to do, each the last changed first.
    public func myIssues() async throws -> [Issue] {
        let found: TaskList = try await connected().call(
            .list, ListArguments(project: project, open: true, limit: Self.readLimit),
        )
        return Array(found.inOrder.compactMap(\.issue).prefix(Self.listLimit))
    }

    /// The open tasks of every project, in the order of ``myIssues()``, or
    /// `nil` when nothing changed there since `mark`.
    public func openIssues(since mark: String?) async throws -> OpenIssues? {
        let client = try await connected()
        // First, so what changes while the tasks are read is read again the next time.
        let now: Stamp = try await client.call(.stamp)
        guard now.stamp != mark else { return nil }
        let found: TaskList = try await client.call(
            .list, ListArguments(project: nil, open: true, limit: Self.readLimit),
        )
        let entries = found.inOrder.compactMap { task in
            task.issue.map { OpenIssues.Entry(issue: $0.withCheckedTitle, scope: task.project) }
        }
        return OpenIssues(entries: entries, mark: now.stamp)
    }

    /// Creates `draft` as a task to do in the project, or in none, and
    /// returns it as the app keeps it. A reference that is a ticket's key or
    /// an `https` address goes there as the task's link, any other as its text.
    ///
    /// The same draft makes one task, however often it goes there. One that
    /// an earlier try made, whose answer was lost, takes the title he has
    /// typed since.
    public func createIssue(_ draft: IssueDraft) async throws -> Issue {
        let isLink = TasksApp.isLink(draft.reference)
        do {
            return try await createIssue(draft, isLink: isLink)
        } catch IssueTrackerError.refused where isLink {
            // It takes no link with a key in it. From a text it leaves the key out.
            return try await createIssue(draft, isLink: false)
        }
    }

    private func createIssue(_ draft: IssueDraft, isLink: Bool) async throws -> Issue {
        let client = try await connected()
        var made: TaskAnswer = try await client.call(.create, CreateArguments(
            title: draft.title, project: project, links: isLink ? [draft.reference] : nil,
            brief: isLink || draft.reference.isEmpty ? nil : draft.reference, source: draft.id.uuidString,
        ))
        if made.existed == true, made.task.title != draft.title {
            made = try await client.call(.update, TitleArguments(id: made.task.id, title: draft.title))
        }
        guard let issue = made.task.issue else { throw IssueTrackerError.unexpectedResponse }
        return issue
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

    /// The program's calls, once it said that it works with the account's tasks.
    func connected() async throws -> TasksAppClient {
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

private struct CreateArguments: Encodable {
    let title: String
    let project: String?
    let links: [String]?
    let brief: String?
    let source: String
}

private struct TitleArguments: Encodable {
    let id: String
    let title: String
}

private struct SearchArguments: Encodable {
    let query: String
    let project: String?
    let limit: Int
}

struct TaskArguments: Encodable {
    let id: String
}

private struct ProjectList: Decodable {
    let projects: [Lossy<ProjectRecord>]
}

/// One of the app's projects.
struct ProjectRecord: Decodable {
    let slug: String
    let name: String
    /// Whether its tasks stay hidden from agents that work elsewhere.
    let isPrivate: Bool?
    /// The host of the site the owner sends its time to from there, or empty
    /// for nowhere. Since 0.7.0.
    let logs: Lossy<String>?

    enum CodingKeys: String, CodingKey {
        case slug, name, logs
        case isPrivate = "private"
    }

    /// The project as a scope, or `nil` when its short name is none.
    var scope: TrackerScope? {
        // The app keeps at most 60 letters, of any alphabet.
        guard !slug.isEmpty, slug.utf8.count <= 240, !slug.holdsSpaceOrControl else { return nil }
        return TrackerScope(id: slug, name: name, isPrivate: isPrivate, sendsTimeTo: site)
    }

    /// ``logs`` as a scope has it, or `nil` for nowhere and for what is no host.
    private var site: String? {
        guard let host = logs?.value, !host.isEmpty, host.utf8.count <= 255, !host.holdsSpaceOrControl
        else { return nil }
        return host.lowercased()
    }
}

private struct TaskList: Decodable {
    let tasks: [Lossy<TaskRecord>]

    /// Those in progress, then in review, then to do, each as the app orders them.
    var inOrder: [TaskRecord] {
        let tasks = tasks.compactMap(\.value)
        return TasksAppTracker.openStates.flatMap { state in tasks.filter { $0.status == state } }
    }
}

private struct Stamp: Decodable {
    let stamp: String
}

private struct SearchResult: Decodable {
    let hits: [Lossy<TaskRecord>]
}

private struct TaskAnswer: Decodable {
    let task: TaskRecord
    /// Whether a creation found the task of an earlier one. Only a creation says so.
    let existed: Bool?
}

/// One task.
private struct TaskRecord: Decodable {
    let id: String
    let title: String
    let status: String?
    let project: String?

    /// The task as an issue, or `nil` when its number is not one. It has no
    /// web address: ``Issue/openAddress`` follows from its number.
    var issue: Issue? {
        TasksApp.key(in: id).map { Issue(trackerKind: .tasksApp, key: $0, title: title) }
    }
}
