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

    /// What a place that a project's issues come from is called in this kind
    /// of tracker, such as a Trello board. It is in English, and it is the
    /// string catalog's key, so the interface translates it.
    public var placeName: String {
        switch self {
        case .jira: "Project"
        case .trello: "Board"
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
}

/// A place in a tracker that a project's issues come from, such as a Trello
/// board or a Jira project. A project keeps its ``id`` as its
/// ``SchemaV3/Project/trackerScope``.
public struct TrackerPlace: Hashable, Identifiable, Sendable {
    /// The place's id in its tracker, such as a board id or a project key.
    public let id: String
    /// The place's name.
    public let name: String

    /// The place `id`, named `name`.
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Why an issue tracker could not do what was asked.
public enum IssueTrackerError: Error, Equatable, Sendable {
    /// The tracker's adapter does not declare this capability.
    case unsupported(TrackerCapability)
    /// The tracker refused the account's key or token.
    case unauthorized
    /// The tracker could not be reached, or did not answer in time.
    case unreachable
    /// The tracker asked to slow down. Nothing is retried by itself.
    case rateLimited
    /// The tracker answered with an error, or with something too large or of
    /// the wrong shape.
    case unexpectedResponse
    /// The account's secret is not where it should be, or cannot be read.
    case missingSecret
    /// The app has no adapter for this kind of tracker, or the account's
    /// address is not one it may send the secret to.
    case unavailable
}

/// One issue tracker, reached through its adapter.
///
/// Each adapter declares its ``capabilities``. A method whose capability it
/// lacks throws ``IssueTrackerError/unsupported(_:)``.
public protocol IssueTracking: Sendable {
    /// What this tracker can do.
    var capabilities: Set<TrackerCapability> { get }

    /// The issues assigned to the user. Needs ``TrackerCapability/listMyIssues``.
    func myIssues() async throws -> [Issue]

    /// The issues that match `text`, as the tracker searches. Needs
    /// ``TrackerCapability/search``.
    func search(_ text: String) async throws -> [Issue]

    /// The issue whose key, id or web address is `reference`, or `nil` when
    /// there is none. Needs ``TrackerCapability/lookUp``.
    func issue(for reference: String) async throws -> Issue?

    /// The places a project can take its issues from, such as the boards or
    /// projects the user can see, by name.
    func places() async throws -> [TrackerPlace]

    /// The name of the user the account belongs to, which also proves that
    /// the account reaches its tracker.
    func accountName() async throws -> String
}

/// A tracker that serves sample issues and places with no network, for tests
/// and the sample data: ``SampleData/issues`` and ``SampleData/places`` by default.
///
/// Its capabilities are set per instance, so one can keep time and another not.
public struct SampleIssueTracker: IssueTracking {
    /// What this tracker can do.
    public let capabilities: Set<TrackerCapability>
    /// The issues it serves.
    public let issues: [Issue]
    /// The places it lists.
    public let placeList: [TrackerPlace]
    /// The name of the user its account belongs to.
    public let userName: String

    /// A sample tracker that can do what `capabilities` holds, everything by
    /// default, and serves `issues` and `places` for the user `userName`.
    public init(
        capabilities: Set<TrackerCapability> = Set(TrackerCapability.allCases),
        issues: [Issue] = SampleData.issues,
        places: [TrackerPlace] = SampleData.places,
        userName: String = "Sample User",
    ) {
        self.capabilities = capabilities
        self.issues = issues
        placeList = places
        self.userName = userName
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

    /// Every sample place.
    public func places() async throws -> [TrackerPlace] {
        placeList
    }

    /// The sample user's name.
    public func accountName() async throws -> String {
        userName
    }

    private func require(_ capability: TrackerCapability) throws(IssueTrackerError) {
        guard capabilities.contains(capability) else { throw .unsupported(capability) }
    }
}
