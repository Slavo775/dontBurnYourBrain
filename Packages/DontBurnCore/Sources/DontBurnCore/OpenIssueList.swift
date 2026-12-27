import Foundation
import Observation

/// All the open issues of a tracker at one moment, see ``TrackerCapability/listOpenIssues``.
public struct OpenIssues: Sendable {
    /// One open issue, and the place in the tracker it is in.
    public struct Entry: Hashable, Sendable {
        /// The issue.
        public let issue: Issue
        /// The ``TrackerScope/id`` it is in, or `nil` for none.
        public let scope: String?

        /// `issue`, which is in `scope`.
        public init(issue: Issue, scope: String?) {
            self.issue = issue
            self.scope = scope
        }
    }

    /// The issues: those in progress first.
    public let entries: [Entry]
    /// What changes when anything in the tracker does.
    public let mark: String

    /// The issues `entries` as the tracker stood at `mark`.
    public init(entries: [Entry], mark: String) {
        self.entries = entries
        self.mark = mark
    }
}

/// The open issues that the command bar starts blocks on, kept in memory
/// from the trackers that give them all at once, see
/// ``TrackerCapability/listOpenIssues``.
///
/// They are read when the bar opens, never while he types, and again only
/// when something changed there. A tracker that can't be reached has none
/// until the next time.
@MainActor
@Observable
public final class OpenIssueList {
    /// The open issues, in each tracker's order.
    public private(set) var entries: [OpenIssues.Entry] = []

    /// What each tracker gave last, by its account's identifier.
    @ObservationIgnored private var kept: [UUID: OpenIssues] = [:]
    @ObservationIgnored private var isReading = false

    /// A list with nothing read yet.
    public init() {}

    /// Reads the open issues of `trackers`, by their account's identifier,
    /// and forgets those of any other. Does nothing while it reads already.
    public func read(_ trackers: [(account: UUID, tracker: any IssueTracking)]) async {
        guard !isReading else { return }
        isReading = true
        defer { isReading = false }
        var now: [UUID: OpenIssues] = [:]
        for (account, tracker) in trackers {
            do {
                now[account] = try await tracker.openIssues(since: kept[account]?.mark) ?? kept[account]
            } catch {
                // It has none now. Why shows where he uses the tracker, in Settings and in Time review.
            }
        }
        kept = now
        entries = trackers.flatMap { now[$0.account]?.entries ?? [] }
    }
}
