import Foundation

// What a tracker answers that lacks a capability: nothing was asked of it.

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

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker's issues are finished in it.
    func finishIssue(_: String, solution _: String, insteadOf _: [String]) async throws {
        throw IssueTrackerError.unsupported(.finishIssue)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker's issues are finished in it.
    func reopenIssue(_: String) async throws {
        throw IssueTrackerError.unsupported(.finishIssue)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker takes no notes from here.
    func addNote(_: IssueNote, to _: String) async throws {
        throw IssueTrackerError.unsupported(.addNote)
    }

    /// Throws ``IssueTrackerError/unsupported(_:)``: this tracker takes no notes from here.
    func holdsNote(_: IssueNote, on _: String) async throws -> Bool {
        throw IssueTrackerError.unsupported(.addNote)
    }
}
