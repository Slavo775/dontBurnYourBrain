import Foundation

/// The kinds of issue tracker. The raw value is stored.
public enum TrackerKind: String, CaseIterable, Sendable {
    /// Jira Cloud.
    case jira
    /// Trello.
    case trello

    /// The tracker's name, which is a brand and is not translated.
    public var name: String {
        switch self {
        case .jira: "Jira"
        case .trello: "Trello"
        }
    }

    /// Whether people know this tracker's scopes by their ids, as Jira
    /// projects by their keys, so a scope is shown with its id. Trello's
    /// board ids mean nothing to them.
    public var hasReadableScopeIDs: Bool {
        self == .jira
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
}

/// Something an issue tracker's adapter can do. A view asks for one, never
/// for a tracker by name.
public enum TrackerCapability: CaseIterable, Sendable {
    /// List the issues assigned to the user.
    case listMyIssues
    /// Search issues by text.
    case search
    /// Look up one issue by its key, id or web address.
    case lookUp
    /// Let blocks and entries link their time to its issues.
    case linkTime
    /// Keep time: accept, change and remove a worklog.
    case keepTime
    /// List the places a project's issues can come from, its scopes, such as
    /// Jira projects or Trello boards.
    case listScopes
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

    /// The issues assigned to the user. Needs ``TrackerCapability/listMyIssues``.
    func myIssues() async throws -> [Issue]

    /// The issues that match `text`, as the tracker searches. Needs
    /// ``TrackerCapability/search``.
    func search(_ text: String) async throws -> [Issue]

    /// The issue whose key, id or web address is `reference`, or `nil` when
    /// there is none. Needs ``TrackerCapability/lookUp``.
    func issue(for reference: String) async throws -> Issue?
}

/// A tracker that serves sample issues and scopes with no network, for tests
/// and the sample data: ``SampleData/issues`` and ``SampleData/trackerScopes``
/// by default.
///
/// Its capabilities are set per instance, so one can keep time and another not.
public struct SampleIssueTracker: IssueTracking {
    /// What this tracker can do.
    public let capabilities: Set<TrackerCapability>
    /// The issues it serves.
    public let issues: [Issue]
    /// The scopes it lists.
    public let listedScopes: [TrackerScope]

    /// A sample tracker that can do what `capabilities` holds, everything by
    /// default, and serves `issues` and `scopes`.
    public init(
        capabilities: Set<TrackerCapability> = Set(TrackerCapability.allCases),
        issues: [Issue] = SampleData.issues,
        scopes: [TrackerScope] = SampleData.trackerScopes,
    ) {
        self.capabilities = capabilities
        self.issues = issues
        listedScopes = scopes
    }

    /// Accepts every sign-in, with no network.
    public func checkSignIn() async throws {}

    /// The sample scopes.
    public func scopes() async throws -> [TrackerScope] {
        try require(.listScopes)
        return listedScopes
    }

    /// Every sample issue.
    public func myIssues() async throws -> [Issue] {
        try require(.listMyIssues)
        return issues
    }

    /// The sample issues whose key or title holds `text`, in any case.
    /// Blank text matches none.
    public func search(_ text: String) async throws -> [Issue] {
        try require(.search)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return issues.filter {
            $0.key.localizedStandardContains(text) || $0.title.localizedStandardContains(text)
        }
    }

    /// The sample issue whose key, in any case, or web address is `reference`.
    public func issue(for reference: String) async throws -> Issue? {
        try require(.lookUp)
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        return issues.first {
            $0.key.caseInsensitiveCompare(reference) == .orderedSame || $0.webAddress?.absoluteString == reference
        }
    }

    private func require(_ capability: TrackerCapability) throws(IssueTrackerError) {
        guard capabilities.contains(capability) else { throw .unsupported(capability) }
    }
}
