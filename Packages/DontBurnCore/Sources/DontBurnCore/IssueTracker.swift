import Foundation

/// The kinds of issue tracker. The raw value is stored.
public enum TrackerKind: String, CaseIterable, Sendable {
    /// Jira Cloud.
    case jira
    /// Trello.
    case trello
    /// The Tasks app, another app on this Mac, see ``TasksApp``.
    case tasksApp
    /// A project's own tasks, which live in the app, see ``OwnTask``.
    case ownTasks

    /// The name of the tracker an account is of, a brand that is not
    /// translated. Read it only for a kind that ``hasAccounts``: own tasks
    /// have no account and no brand, so theirs is empty, and the interface
    /// names them from its string catalog instead.
    public var name: String {
        switch self {
        case .jira: "Jira"
        case .trello: "Trello"
        case .tasksApp: "Tasks app"
        case .ownTasks: ""
        }
    }

    /// Whether a tracker of this kind is reached through an account, so
    /// Settings offers to add one. Own tasks live in the app and have none.
    public var hasAccounts: Bool {
        switch self {
        case .jira, .trello, .tasksApp: true
        case .ownTasks: false
        }
    }

    /// Whether other people see what is in the tracker, as the issues of a
    /// site. The Tasks app is on this Mac and the owner's alone.
    public var isShared: Bool {
        self == .jira || self == .trello
    }

    /// Whether the time review rounds the tracked time of a row for this
    /// tracker by its workspace's step. Time for the Tasks app goes there in
    /// whole minutes, because nobody bills from it, and one workspace can
    /// hold a project of each.
    public var takesRoundedTime: Bool {
        self != .tasksApp
    }

    /// `comment` as a worklog in this tracker keeps it: as it is, or on one
    /// line for the Tasks app, see ``TasksApp/note(_:)``.
    func worklogComment(_ comment: String) -> String {
        self == .tasksApp ? TasksApp.note(comment) : comment
    }

    /// The longest comment of a worklog, in UTF-16 code units.
    var commentLimit: Int {
        self == .tasksApp ? TasksApp.noteLimit : TimeReview.commentLimit
    }

    /// Whether a key names an issue only together with its account. Every
    /// folder of the Tasks app has a `T-1` of its own. An issue of Jira or a
    /// card of Trello is known by its key.
    var hasKeysPerAccount: Bool {
        self == .tasksApp
    }

    /// Whether an account of this kind signs in with a secret, which the
    /// Keychain keeps. The Tasks app is on this Mac and asks for none.
    public var hasSignIn: Bool {
        switch self {
        case .jira, .trello: true
        case .tasksApp, .ownTasks: false
        }
    }

    /// Whether people name this tracker's issues by keys they type, such as
    /// `ACM-412` or `#31`, so the issue picker offers to use a typed key and
    /// looks it up. An own task's key is its identifier, which nobody types,
    /// so text typed for own tasks is searched, a reference included.
    public var hasTypedKeys: Bool {
        switch self {
        case .jira, .trello, .tasksApp: true
        case .ownTasks: false
        }
    }

    /// Whether `text`, a typed key or address, can name one of this tracker's
    /// issues. A task of the Tasks app is named by its number alone, such as
    /// `T-42`. A ticket's key or address is searched for there, because the
    /// task made for that ticket holds it.
    public func canBeNamed(by text: String) -> Bool {
        self != .tasksApp || TasksApp.key(in: text) != nil
    }

    /// Whether people know this tracker's scopes by their ids, as Jira
    /// projects by their keys, so a scope is shown with its id. Trello's
    /// board ids mean nothing to them, and the Tasks app shows its projects
    /// by name.
    public var hasReadableScopeIDs: Bool {
        self == .jira
    }

    /// What a tracker of this kind can do: the one list its adapter and its
    /// sample tracker declare, so a capability is known without reading the
    /// account's sign-in.
    public var capabilities: Set<TrackerCapability> {
        switch self {
        case .jira: [.listMyIssues, .search, .lookUp, .linkTime, .keepTime, .listScopes]
        case .tasksApp: [
                .listMyIssues, .search, .lookUp, .linkTime, .keepTime, .keepAgentTime, .listScopes, .listOpenIssues,
                .createIssue,
            ]
        case .trello: [.listMyIssues, .search, .lookUp, .linkTime, .listScopes]
        case .ownTasks: [.listMyIssues, .search, .lookUp, .linkTime, .createAndEdit]
        }
    }
}

/// One issue in a tracker, as a plain value.
public struct Issue: Hashable, Sendable {
    /// The kind of tracker the issue lives in, or `nil` for an issue typed by hand.
    public let trackerKind: TrackerKind?
    /// The issue's key or id in its tracker, such as `ACM-412`.
    public let key: String
    /// The issue's title.
    public let title: String
    /// The issue's web address, or `nil` for none. Only an `https` or `http`
    /// address is kept.
    public let webAddress: URL?

    /// An issue of `trackerKind`, or typed by hand when it is `nil`.
    ///
    /// A `webAddress` that is not `https` or `http` is dropped, because opening
    /// any other kind, such as a file, could do more than show a web page.
    public init(trackerKind: TrackerKind?, key: String, title: String, webAddress: URL? = nil) {
        self.trackerKind = trackerKind
        self.key = key
        self.title = title
        self.webAddress = ["https", "http"].contains(webAddress?.scheme?.lowercased()) ? webAddress : nil
    }

    /// ``webAddress`` when it may be opened in the browser, or `nil`: only an
    /// `https` address with a host and without a user name. A plain `http`
    /// one, as the Dev build's Trello stand-in gives, is never offered.
    public var browserAddress: URL? {
        webAddress.flatMap { IssueReport.isBrowserAddress($0) ? $0 : nil }
    }

    /// Where the owner can open this issue, or `nil` for nowhere: a task of
    /// the Tasks app in that app, and any other issue at its
    /// ``browserAddress``, also a ticket of a project on the Tasks app.
    public var openAddress: URL? {
        (trackerKind == .tasksApp ? TasksApp.address(ofTask: key) : nil) ?? browserAddress
    }

    /// This issue, from a tracker, with its title held to the agent's rule,
    /// ``IssueReport/shownTitle(_:)``: trimmed, and empty when it is refused.
    public var withCheckedTitle: Issue {
        Issue(trackerKind: trackerKind, key: key, title: IssueReport.shownTitle(title) ?? "", webAddress: webAddress)
    }
}

/// Something an issue tracker's adapter can do. A view asks for one, never
/// for a tracker by name.
public enum TrackerCapability: CaseIterable, Sendable {
    /// List the issues assigned to the user, or for own tasks and the Tasks
    /// app, the project's open tasks.
    case listMyIssues
    /// Search issues by text.
    case search
    /// Look up one issue by its key, id or web address.
    case lookUp
    /// Let blocks and entries link their time to its issues.
    case linkTime
    /// Keep time: accept, change and remove a worklog.
    case keepTime
    /// Keep agents' time apart from the owner's: a worklog says whose it is,
    /// so a row of the time review sends up to two. For any other tracker
    /// the owner's worklog holds both.
    case keepAgentTime
    /// List the places a project's issues can come from, its scopes, such as
    /// Jira projects or Trello boards.
    case listScopes
    /// Create its issues in the app and edit them, as own tasks, through
    /// ``OwnTaskRoster``.
    case createAndEdit
    /// Give all its open issues at once, on this Mac and at no cost, and say
    /// when one changed, so the command bar keeps them at hand and starts a
    /// block on one.
    case listOpenIssues
    /// Create an issue from a title and a reference, as "New task…" in a
    /// picker asks.
    case createIssue
}

/// One place in a tracker that a project's issues can come from, such as a
/// Jira project or a Trello board.
public struct TrackerScope: Hashable, Sendable {
    /// What ``SchemaV3/Project/trackerScope`` stores, such as the Jira project key `ACM`.
    public let id: String
    /// The name the tracker shows.
    public let name: String

    /// The scope `id`, named `name`.
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Why an issue tracker could not do what was asked.
public enum IssueTrackerError: Error, Equatable, Sendable {
    /// The tracker's adapter does not declare this capability.
    case unsupported(TrackerCapability)
    /// The tracker refused the sign-in: a wrong email or token, or one that expired.
    case signInRefused
    /// The account has no permission for what was asked.
    case noPermission
    /// The project's scope does not exist in the tracker, or the account cannot see it.
    case scopeNotVisible
    /// Nothing answered at that address as the tracker would, so the address is probably wrong.
    case notFound
    /// The tracker could not be reached: no network, no such host, or no answer in time.
    case unreachable
    /// The tracker asked to wait, and kept asking, or asked for longer than the app waits.
    case busy
    /// The tracker's answer was too large, of a shape or status the app does not expect.
    case unexpectedResponse
    /// A change went out and no answer came, as when the connection dropped
    /// or timed out after the request was sent, so whether the tracker made
    /// it is unknown.
    case noAnswer
}

/// What one worklog sends to a tracker.
public struct WorklogDraft: Hashable, Sendable {
    /// The time, in seconds.
    public let seconds: Int
    /// When the work started.
    public let start: Date
    /// The time zone `start` is written in, the Mac's.
    public let timeZone: TimeZone
    /// The comment, empty for none.
    public let comment: String
    /// Whether it is agents' time, for a tracker that keeps it apart, see
    /// ``TrackerCapability/keepAgentTime``. No other gets such a draft.
    public let isAgents: Bool

    /// A worklog of `seconds` from `start`, written in `timeZone`, with
    /// `comment`, of the owner's time or of agents'.
    public init(seconds: Int, start: Date, timeZone: TimeZone, comment: String, isAgents: Bool = false) {
        self.seconds = seconds
        self.start = start
        self.timeZone = timeZone
        self.comment = comment
        self.isAgents = isAgents
    }
}

/// One worklog as a tracker keeps it.
public struct Worklog: Hashable, Sendable {
    /// The tracker's id of the worklog.
    public let id: String
    /// The time, in seconds.
    public let seconds: Int
    /// The comment as plain text, empty for none.
    public let comment: String
    /// Whether an add found it there already and made none, as a tracker
    /// does that keeps the same stretch once.
    public let wasThere: Bool

    /// The worklog `id` of `seconds`, with `comment`, new unless it `wasThere`.
    public init(id: String, seconds: Int, comment: String, wasThere: Bool = false) {
        self.id = id
        self.seconds = seconds
        self.comment = comment
        self.wasThere = wasThere
    }
}

/// One issue tracker, reached through its adapter.
///
/// Each adapter declares its ``capabilities``. A method whose capability it
/// lacks throws ``IssueTrackerError/unsupported(_:)``.
public protocol IssueTracking: Sendable {
    /// What this tracker can do.
    var capabilities: Set<TrackerCapability> { get }

    /// Checks that the tracker accepts the account's sign-in. Throws why not.
    func checkSignIn() async throws

    /// The scopes the account can see, such as its Jira projects. Needs
    /// ``TrackerCapability/listScopes``.
    func scopes() async throws -> [TrackerScope]

    /// The issues assigned to the user, or for own tasks and the Tasks app,
    /// the project's open tasks. Needs ``TrackerCapability/listMyIssues``.
    func myIssues() async throws -> [Issue]

    /// The issues that match `text`, as the tracker searches. Needs
    /// ``TrackerCapability/search``.
    func search(_ text: String) async throws -> [Issue]

    /// The issue whose key, id or web address is `reference`, or `nil` when
    /// there is none. Needs ``TrackerCapability/lookUp``.
    ///
    /// `reference` comes from outside the app, from an agent or typed, so it
    /// never becomes a request's path: the adapter reads a key, an id or an
    /// address out of it, checks its shape, and puts only what passed into
    /// the path, as one segment, so a reference such as `../..` reaches no
    /// other path. Where ``canLookUp(_:)`` is false, it sends nothing.
    func issue(for reference: String) async throws -> Issue?

    /// Whether ``issue(for:)`` can tell whether `reference` names an issue, so
    /// its `nil` means there is none. When it is false, as for a Trello
    /// number on a project with no board, its `nil` says nothing. Asks nothing
    /// of the tracker.
    func canLookUp(_ reference: String) -> Bool

    /// Adds `draft` as a worklog to the issue `issueKey`, and returns it.
    /// Needs ``TrackerCapability/keepTime``.
    ///
    /// Throws ``IssueTrackerError/noAnswer`` when the request went out and no
    /// answer came, so the worklog may exist: look for it with
    /// ``worklog(matching:on:besides:)`` before adding it again.
    func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog

    /// Changes the worklog `id` of the issue `issueKey` to `seconds` and
    /// `comment`, and returns it. Its start stays. Needs ``TrackerCapability/keepTime``.
    func updateWorklog(_ id: String, on issueKey: String, seconds: Int, comment: String) async throws -> Worklog

    /// Removes the worklog `id` of the issue `issueKey`. Needs ``TrackerCapability/keepTime``.
    func removeWorklog(_ id: String, from issueKey: String) async throws

    /// The worklog `id` of the issue `issueKey`, or `nil` when the tracker
    /// says it is gone. Any other failure throws. Needs ``TrackerCapability/keepTime``.
    func worklog(_ id: String, on issueKey: String) async throws -> Worklog?

    /// The worklog of the issue `issueKey` that adding `draft` made, or `nil`
    /// for none, for an add whose answer was lost. Never one of `ids`, which
    /// others hold. Needs ``TrackerCapability/keepTime``.
    func worklog(matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>) async throws -> Worklog?

    /// All the open issues, in every scope, or `nil` when nothing changed
    /// there since `mark`, that of an earlier answer. Needs
    /// ``TrackerCapability/listOpenIssues``.
    func openIssues(since mark: String?) async throws -> OpenIssues?

    /// Creates `draft` in the scope this adapter was made for, and returns
    /// the issue. The same draft again gives the issue it made before. Needs
    /// ``TrackerCapability/createIssue``.
    func createIssue(_ draft: IssueDraft) async throws -> Issue
}

public extension IssueTracking {
    /// Whether ``issue(for:)`` can tell about `reference`: always, unless the
    /// adapter says otherwise.
    func canLookUp(_: String) -> Bool {
        true
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker keeps no time.
    func addWorklog(_: WorklogDraft, to _: String) async throws -> Worklog {
        throw IssueTrackerError.unsupported(.keepTime)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker keeps no time.
    func updateWorklog(_: String, on _: String, seconds _: Int, comment _: String) async throws -> Worklog {
        throw IssueTrackerError.unsupported(.keepTime)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker keeps no time.
    func removeWorklog(_: String, from _: String) async throws {
        throw IssueTrackerError.unsupported(.keepTime)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker keeps no time.
    func worklog(_: String, on _: String) async throws -> Worklog? {
        throw IssueTrackerError.unsupported(.keepTime)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker keeps no time.
    func worklog(matching _: WorklogDraft, on _: String, besides _: Set<String>) async throws -> Worklog? {
        throw IssueTrackerError.unsupported(.keepTime)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker lists no open issues at once.
    func openIssues(since _: String?) async throws -> OpenIssues? {
        throw IssueTrackerError.unsupported(.listOpenIssues)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker creates no issues.
    func createIssue(_: IssueDraft) async throws -> Issue {
        throw IssueTrackerError.unsupported(.createIssue)
    }
}
