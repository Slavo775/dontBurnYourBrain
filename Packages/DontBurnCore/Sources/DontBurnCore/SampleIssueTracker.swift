#if DEBUG
import Foundation
import Synchronization

/// A tracker that serves sample issues and scopes with no network, for tests
/// and the sample data: ``SampleData/issues`` and ``SampleData/trackerScopes``
/// by default.
///
/// Its capabilities are set per instance, so one can keep time and another
/// not. One that keeps time keeps its worklogs in memory, shared by its
/// copies, and so does one that creates or finishes issues.
public struct SampleIssueTracker: IssueTracking {
    /// What this tracker can do.
    public let capabilities: Set<TrackerCapability>
    /// The issues it serves, all assigned to the user.
    public let issues: [Issue]
    /// The issues assigned to someone else, which only search and lookup find.
    public let others: [Issue]
    /// The scopes it lists.
    public let listedScopes: [TrackerScope]
    private let worklogs: SampleWorklogs
    let changes = SampleChanges()

    /// A sample tracker that can do what `capabilities` holds, by default
    /// everything but creating and editing, since its issues are fixed, and
    /// serves `issues`, `others` and `scopes`. It starts with `worklogs`, by
    /// issue key.
    public init(
        capabilities: Set<TrackerCapability> = Set(TrackerCapability.allCases)
            .subtracting([.createAndEdit, .createIssue, .listOpenIssues, .finishIssue, .addNote, .takeTasks,
                          .keepAnyTime]),
        issues: [Issue] = SampleData.issues,
        others: [Issue] = [],
        scopes: [TrackerScope] = SampleData.trackerScopes,
        worklogs: [String: [Worklog]] = [:],
    ) {
        self.capabilities = capabilities
        self.issues = issues
        self.others = others
        listedScopes = scopes
        self.worklogs = SampleWorklogs(worklogs)
    }

    /// Accepts every sign-in, with no network.
    public func checkSignIn() async throws {}

    /// The sample scopes, then those made here.
    public func scopes() async throws -> [TrackerScope] {
        try require(.listScopes)
        return listedScopes + changes.scopes
    }

    /// Every sample issue, then those created here, without those finished here.
    public func myIssues() async throws -> [Issue] {
        try require(.listMyIssues)
        return open
    }

    /// The issues of ``myIssues()``, each in the first scope.
    public func openIssues(since mark: String?) async throws -> OpenIssues? {
        try require(.listOpenIssues)
        let open = open, now = open.map(\.key).joined(separator: " ")
        guard mark != now else { return nil }
        let entries = open.map { OpenIssues.Entry(issue: $0, scope: listedScopes.first?.id) }
        return OpenIssues(entries: entries, mark: now)
    }

    /// Creates `draft` as the next number after the ones it serves.
    public func createIssue(_ draft: IssueDraft) async throws -> Issue {
        try require(.createIssue)
        return changes.create(draft, after: issues + others)
    }

    /// Takes the issue `issueKey` off the open ones. The solution is not kept.
    public func finishIssue(_ issueKey: String, solution _: String, insteadOf _: [String]) async throws {
        try require(.finishIssue)
        guard served(issueKey) != nil else { throw IssueTrackerError.notFound }
        changes.set(issueKey, isDone: true)
    }

    /// Puts the issue `issueKey` back among the open ones.
    public func reopenIssue(_ issueKey: String) async throws {
        try require(.finishIssue)
        changes.set(issueKey, isDone: false)
    }

    /// Accepts `note`, and keeps it as the last one of the issue `issueKey`.
    public func addNote(_ note: IssueNote, to issueKey: String) async throws {
        try require(.addNote)
        guard served(issueKey) != nil else { throw IssueTrackerError.notFound }
        changes.keep(note, on: issueKey)
    }

    /// Whether `note` is the last one of the issue `issueKey`.
    public func holdsNote(_ note: IssueNote, on issueKey: String) async throws -> Bool {
        try require(.addNote)
        return changes.lastNote(on: issueKey) == note
    }

    /// The sample issues, its own then the others, whose key or title holds
    /// `text`, in any case. Blank text matches none.
    public func search(_ text: String) async throws -> [Issue] {
        try require(.search)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return (issues + others + changes.created).filter {
            $0.key.localizedStandardContains(text) || $0.title.localizedStandardContains(text)
        }
    }

    /// The sample issue, its own or another, whose key, in any case, or web
    /// address is `reference`.
    public func issue(for reference: String) async throws -> Issue? {
        try require(.lookUp)
        return served(reference)
    }

    /// Keeps `draft` as a worklog of the sample issue `issueKey`. Throws
    /// ``IssueTrackerError/notFound`` for a key it does not serve.
    public func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog {
        try require(.keepTime)
        guard served(issueKey) != nil else { throw IssueTrackerError.notFound }
        return worklogs.add(draft, to: issueKey.uppercased())
    }

    /// Keeps `draft` on `issueKey`, or on the issue of the topic's title, made the first time.
    public func addWorklog(
        _ draft: WorklogDraft, for topic: TimeTopic, onto issueKey: String?, in _: String,
    ) async throws -> CopiedWorklog {
        try require(.keepAnyTime)
        let new = IssueDraft(id: UUID(), title: Self.title(of: topic), reference: "")
        let issue = issue(for: topic, onto: issueKey) ?? changes.create(new, after: issues + others)
        return CopiedWorklog(issueKey: issue.key, worklog: worklogs.add(draft, to: issue.key))
    }

    /// The kept worklog of `draft` on `issueKey`, or on the issue of the topic's title, or `nil`.
    public func worklog(
        matching draft: WorklogDraft, for topic: TimeTopic, onto issueKey: String?, in _: String,
    ) async throws -> CopiedWorklog? {
        try require(.keepAnyTime)
        guard let key = issue(for: topic, onto: issueKey)?.key,
              let found = try await worklog(matching: draft, on: key, besides: [])
        else { return nil }
        return CopiedWorklog(issueKey: key, worklog: found)
    }

    /// Changes the kept worklog `id`. Throws ``IssueTrackerError/notFound`` when there is none.
    public func updateWorklog(
        _ id: String, on issueKey: String, seconds: Int, comment: String,
    ) async throws -> Worklog {
        try require(.keepTime)
        guard let worklog = worklogs.update(id, on: issueKey.uppercased(), seconds: seconds, comment: comment) else {
            throw IssueTrackerError.notFound
        }
        return worklog
    }

    /// Removes the kept worklog `id`. Throws ``IssueTrackerError/notFound`` when there is none.
    public func removeWorklog(_ id: String, from issueKey: String) async throws {
        try require(.keepTime)
        guard worklogs.remove(id, from: issueKey.uppercased()) else { throw IssueTrackerError.notFound }
    }

    /// The kept worklog `id`, or `nil` when there is none.
    public func worklog(_ id: String, on issueKey: String) async throws -> Worklog? {
        try require(.keepTime)
        return worklogs.worklog(on: issueKey.uppercased()) { $0.worklog.id == id }
    }

    /// The kept worklog with `draft`'s seconds and start, of the same one's
    /// time, or `nil` when there is none.
    public func worklog(
        matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>,
    ) async throws -> Worklog? {
        try require(.keepTime)
        return worklogs.worklog(on: issueKey.uppercased()) {
            $0.worklog.seconds == draft.seconds && $0.start == draft.start && $0.isAgents == draft.isAgents
                && !ids.contains($0.worklog.id)
        }
    }

    /// The issue that keeps time on `topic`: `issueKey`, or the one of its title, or `nil` before the first time.
    private func issue(for topic: TimeTopic, onto issueKey: String?) -> Issue? {
        let title = Self.title(of: topic)
        return issueKey.flatMap(served) ?? (issues + others + changes.created).first { $0.title == title }
    }

    private static func title(of topic: TimeTopic) -> String {
        topic.title.isEmpty ? topic.isMeetings ? "Meetings" : "Time without a task" : topic.title
    }

    /// The issues that are not finished here.
    private var open: [Issue] {
        (issues + changes.created).filter { !changes.isDone($0.key) }
    }

    /// The issue it serves whose key, in any case, or web address is `reference`, or `nil`.
    private func served(_ reference: String) -> Issue? {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        return (issues + others + changes.created).first {
            $0.key.caseInsensitiveCompare(reference) == .orderedSame || $0.webAddress?.absoluteString == reference
        }
    }

    func require(_ capability: TrackerCapability) throws(IssueTrackerError) {
        guard capabilities.contains(capability) else { throw .unsupported(capability) }
    }
}

/// The worklogs of a ``SampleIssueTracker``, by issue key, in memory.
private final class SampleWorklogs: Sendable {
    struct Kept {
        var worklog: Worklog
        /// When it started, or `distantPast` for one it started with.
        let start: Date
        /// Whether it is agents' time.
        var isAgents = false
    }

    private let state: Mutex<(next: Int, byKey: [String: [Kept]])>

    init(_ worklogs: [String: [Worklog]]) {
        let byKey = worklogs.mapValues { $0.map { Kept(worklog: $0, start: .distantPast) } }
        state = Mutex((30001, byKey))
    }

    func add(_ draft: WorklogDraft, to key: String) -> Worklog {
        state.withLock { state in
            let worklog = Worklog(id: String(state.next), seconds: draft.seconds, comment: draft.comment)
            state.next += 1
            state.byKey[key, default: []].append(Kept(worklog: worklog, start: draft.start, isAgents: draft.isAgents))
            return worklog
        }
    }

    func update(_ id: String, on key: String, seconds: Int, comment: String) -> Worklog? {
        state.withLock { state in
            guard let index = state.byKey[key]?.firstIndex(where: { $0.worklog.id == id }) else { return nil }
            let worklog = Worklog(id: id, seconds: seconds, comment: comment)
            state.byKey[key]?[index].worklog = worklog
            return worklog
        }
    }

    func remove(_ id: String, from key: String) -> Bool {
        state.withLock { state in
            guard let index = state.byKey[key]?.firstIndex(where: { $0.worklog.id == id }) else { return false }
            state.byKey[key]?.remove(at: index)
            return true
        }
    }

    func worklog(on key: String, where matches: (Kept) -> Bool) -> Worklog? {
        state.withLock { $0.byKey[key]?.first(where: matches)?.worklog }
    }
}
#endif
