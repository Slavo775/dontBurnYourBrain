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
    /// issue with none. Or an own task with an account, or for a project
    /// that does not use own tasks.
    case trackerKindMismatch
    /// The project's time is not tracked, so its blocks and entries name no
    /// issue, see ``Issue/isOffered(for:)``.
    case notTimeTracked
}

public extension IssueLink {
    /// Checks that a block or an entry naming `project` may name `issue` from
    /// `account`, or typed by hand when `account` is `nil`.
    ///
    /// An own task fits with no account, for a project that uses own tasks,
    /// whether or not it also has an account. Otherwise, when the project has
    /// a tracker account, the issue must come from that account. The
    /// project's ``SchemaV16/Project/trackerScope`` is not checked. With no
    /// project, or a project without an account, only an issue typed by hand
    /// fits. Either way the issue's tracker kind must be its account's, and
    /// `nil` only with no account.
    static func checkLinkable(
        _ issue: Issue, from account: TrackerAccount?, for project: Project?,
    ) throws(IssueLinkError) {
        if issue.trackerKind == .ownTasks {
            guard account == nil, project?.usesOwnTasks == true else { throw .trackerKindMismatch }
            return
        }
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

public extension Issue {
    /// Whether a block or an entry naming `project` may be given an issue:
    /// with no project, or one whose time is tracked. One that names an
    /// untracked project keeps the issue it has, which can only be taken off.
    static func isOffered(for project: Project?) -> Bool {
        project?.isTimeTracked != false
    }

    /// Whether a form shows the issue of a block or an entry naming
    /// `project` that has `issue`: when one is offered, see
    /// ``isOffered(for:)``, and when it has one, which can then be taken off.
    static func isShown(_ issue: Issue?, for project: Project?) -> Bool {
        issue != nil || isOffered(for: project)
    }

    /// This issue as a block or an entry naming `project` links it, with the
    /// account it is linked from, or `nil` when it cannot be: for a project
    /// whose time is not tracked, see ``isOffered(for:)``, and as follows.
    ///
    /// An own task stays as it is, with no account, for a project that uses
    /// own tasks, and cannot be linked for any other. It never becomes an
    /// issue typed by hand, whose key would be the task's identifier.
    /// With a tracker account on the project, the issue is that account's:
    /// one of its kind as it is, and a key alone, typed or reported by an
    /// agent, as an issue of the account's kind, since the picker that
    /// offered it was the project's. An issue of another tracker kind cannot
    /// be linked. With no project, or a project without an account, the
    /// issue is kept as typed by hand: its key, title and address, with no
    /// tracker. What comes out always passes ``IssueLink/checkLinkable(_:from:for:)``.
    func linkable(for project: Project?) -> (issue: Issue, account: TrackerAccount?)? {
        guard Self.isOffered(for: project) else { return nil }
        if trackerKind == .ownTasks {
            return project?.usesOwnTasks == true ? (self, nil) : nil
        }
        let account = project?.trackerAccount
        guard trackerKind == nil || account == nil || trackerKind == account?.kind else { return nil }
        let issue = Issue(trackerKind: account?.kind, key: key, title: title, webAddress: webAddress)
        return (issue, account)
    }
}

extension Issue {
    /// Throws when a block or an entry naming `project` cannot link this
    /// issue, see ``linkable(for:)``: ``IssueLinkError/notTimeTracked`` for a
    /// project whose time is not tracked, otherwise ``IssueLinkError/trackerKindMismatch``.
    func checkLinkable(for project: Project?) throws(IssueLinkError) {
        _ = try fitted(self, to: project)
    }
}

extension TimeBlock {
    /// Names `issue` for this block as its project takes it, see
    /// ``Issue/linkable(for:)``, or clears it with `nil`, also for a project
    /// whose time is not tracked. Throws as ``Issue/checkLinkable(for:)``
    /// does, and leaves the block as it was.
    func link(fitting issue: Issue?) throws(IssueLinkError) {
        let fitted = try fitted(issue, to: project)
        try link(fitted?.issue, from: fitted?.account)
    }
}

extension TimeEntry {
    /// Names `issue` for this entry as its project takes it, see
    /// ``Issue/linkable(for:)``, or clears it with `nil`. Throws as
    /// ``TimeBlock/link(fitting:)`` does.
    func link(fitting issue: Issue?) throws(IssueLinkError) {
        let fitted = try fitted(issue, to: project)
        try link(fitted?.issue, from: fitted?.account)
    }
}

extension IssueLink {
    /// A link of its own with the same snapshot, for another block or entry.
    func copied() -> IssueLink {
        IssueLink(issue, from: trackerAccount)
    }

    /// Whether the time on this issue stays in the app, as on an own task:
    /// its tracker kind has no accounts, so no tracker could take it, and
    /// its key is the task's identifier, which is never shown. An issue
    /// typed by hand, or of another account's tracker, is not: the review
    /// shows it, and sends only what the project's account linked.
    var staysInApp: Bool {
        trackerKind.map { !$0.hasAccounts } ?? false
    }
}

/// `issue` as ``Issue/linkable(for:)`` fits it to `project`, or `nil` for no issue.
private func fitted(
    _ issue: Issue?, to project: Project?,
) throws(IssueLinkError) -> (issue: Issue, account: TrackerAccount?)? {
    guard let issue else { return nil }
    guard let fitted = issue.linkable(for: project) else {
        throw Issue.isOffered(for: project) ? .trackerKindMismatch : .notTimeTracked
    }
    return fitted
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
