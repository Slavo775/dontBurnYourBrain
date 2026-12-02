import Foundation

/// The kinds of issue tracker. The raw value is stored.
public enum TrackerKind: String, CaseIterable, Sendable {
    /// Jira Cloud.
    case jira
    /// Trello.
    case trello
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

/// Why an issue tracker could not do what was asked.
public enum IssueTrackerError: Error, Equatable, Sendable {
    /// The tracker's adapter does not declare this capability.
    case unsupported(TrackerCapability)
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
}

/// A tracker that serves ``SampleData/issues`` with no network, for tests and
/// the sample data.
///
/// Its capabilities are set per instance, so one can keep time and another not.
public struct SampleIssueTracker: IssueTracking {
    /// What this tracker can do.
    public let capabilities: Set<TrackerCapability>

    /// A sample tracker that can do what `capabilities` holds, everything by default.
    public init(capabilities: Set<TrackerCapability> = Set(TrackerCapability.allCases)) {
        self.capabilities = capabilities
    }

    /// Every sample issue.
    public func myIssues() async throws -> [Issue] {
        try require(.listMyIssues)
        return SampleData.issues
    }

    /// The sample issues whose key or title holds `text`, in any case.
    /// Blank text matches none.
    public func search(_ text: String) async throws -> [Issue] {
        try require(.search)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return SampleData.issues.filter {
            $0.key.localizedStandardContains(text) || $0.title.localizedStandardContains(text)
        }
    }

    /// The sample issue whose key, in any case, or web address is `reference`.
    public func issue(for reference: String) async throws -> Issue? {
        try require(.lookUp)
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        return SampleData.issues.first {
            $0.key.caseInsensitiveCompare(reference) == .orderedSame || $0.webAddress?.absoluteString == reference
        }
    }

    private func require(_ capability: TrackerCapability) throws(IssueTrackerError) {
        guard capabilities.contains(capability) else { throw .unsupported(capability) }
    }
}
