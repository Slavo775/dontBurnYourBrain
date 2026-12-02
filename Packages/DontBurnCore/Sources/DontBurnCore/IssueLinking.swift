import Foundation

/// Why a block or an entry may not name an issue.
public enum IssueLinkError: Error, Equatable, Sendable {
    /// The project has a tracker account, and the issue is given with another
    /// account or with none.
    case notFromProjectTracker
    /// There is no project, or its project has no tracker account, so only an
    /// issue typed by hand fits.
    case noProjectTracker
    /// The issue's tracker kind is not its account's: a Trello issue with a
    /// Jira account, an issue typed by hand with an account, or a tracker's
    /// issue with none.
    case trackerKindMismatch
}

public extension IssueLink {
    /// Checks that a block or an entry naming `project` may name `issue` from
    /// `account`, or typed by hand when `account` is `nil`.
    ///
    /// When the project has a tracker account, the issue must come from that
    /// account. The project's ``SchemaV3/Project/trackerScope`` is not checked.
    /// With no project, or a project without an account, only an issue typed
    /// by hand fits. Either way the issue's tracker kind must be its account's,
    /// and `nil` only with no account.
    static func checkLinkable(
        _ issue: Issue, from account: TrackerAccount?, for project: Project?,
    ) throws(IssueLinkError) {
        if let own = project?.trackerAccount {
            guard own.id == account?.id else { throw .notFromProjectTracker }
        } else {
            guard account == nil else { throw .noProjectTracker }
        }
        guard issue.trackerKind == account?.kind else { throw .trackerKindMismatch }
    }
}

public extension TimeBlock {
    /// Names `issue` for this block, from `account` or typed by hand when
    /// `account` is `nil`, or clears it with `nil`.
    ///
    /// Throws, and leaves the block as it was, when the issue does not fit the
    /// block's project or `account`. See ``IssueLink/checkLinkable(_:from:for:)``.
    /// The rule is checked only here: a later change of the project or of its
    /// tracker account does not undo it.
    func link(_ issue: Issue?, from account: TrackerAccount? = nil) throws(IssueLinkError) {
        issueLink = try relinked(issueLink, to: issue, from: account, for: project)
    }
}

public extension TimeEntry {
    /// Names `issue` for this entry, from `account` or typed by hand when
    /// `account` is `nil`, or clears it with `nil`.
    ///
    /// Throws, and leaves the entry as it was, when the issue does not fit the
    /// entry's project or `account`. See ``IssueLink/checkLinkable(_:from:for:)``.
    /// The rule is checked only here: a later change of the project or of its
    /// tracker account does not undo it.
    func link(_ issue: Issue?, from account: TrackerAccount? = nil) throws(IssueLinkError) {
        issueLink = try relinked(issueLink, to: issue, from: account, for: project)
    }
}

/// The link that `current` becomes for `issue` from `account`, checked against `project`.
private func relinked(
    _ current: IssueLink?, to issue: Issue?, from account: TrackerAccount?, for project: Project?,
) throws(IssueLinkError) -> IssueLink? {
    guard let issue else {
        // A link belongs to its block or entry alone, so clearing it deletes it.
        if let current {
            current.modelContext?.delete(current)
        }
        return nil
    }
    try IssueLink.checkLinkable(issue, from: account, for: project)
    guard let current else { return IssueLink(issue, from: account) }
    current.take(issue, from: account)
    return current
}
