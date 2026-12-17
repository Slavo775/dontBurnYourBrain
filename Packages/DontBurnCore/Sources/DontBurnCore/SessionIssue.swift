import Foundation

/// An issue a session works on, or worked on before.
public struct SessionIssue: Codable, Equatable, Sendable {
    /// Who set an issue on a session.
    public enum Origin: String, Codable, Sendable {
        /// The session's agent, with the hook tool's `issue` command.
        case agent
        /// The owner, by hand.
        case owner
    }

    /// The issue's key, such as `ACM-412`.
    public let key: String
    /// The issue's title, or `nil` for none. Plain text, never markup.
    public fileprivate(set) var title: String?
    /// The issue's web address, or `nil` for none.
    public fileprivate(set) var address: URL?
    /// Who set the issue.
    public let origin: Origin
    /// Whether the tracker of the session's project was asked and knows no
    /// issue with this key. See ``lookedUp(in:)``.
    public fileprivate(set) var isNotFound = false

    /// The issue `key`, set by `origin`.
    public init(key: String, title: String? = nil, address: URL? = nil, origin: Origin) {
        self.key = key
        self.title = title
        self.address = address
        self.origin = origin
    }

    /// ``address`` when it may be opened in the browser, or `nil`: only an
    /// `https` address with a host and without a user name. The app opens it
    /// only when the owner asks.
    public var browserAddress: URL? {
        address.flatMap { IssueReport.isBrowserAddress($0) ? $0 : nil }
    }

    /// This issue as a plain one, typed by hand, as the issue picker lists it.
    public var issue: Issue {
        Issue(trackerKind: nil, key: key, title: title ?? "", webAddress: address)
    }

    /// What `tracker` answers about this issue's key, for a session whose
    /// project has a tracker connected, or `nil` when it gives no answer.
    ///
    /// When the tracker finds the key, the answer holds its address, and its
    /// title when ``IssueReport/shownTitle(_:)`` takes it, either `nil` when
    /// the tracker gave none. When it knows no such issue, the answer is this
    /// issue marked ``isNotFound``. When it fails, is cancelled, cannot look
    /// issues up, or cannot tell about this key, as
    /// ``IssueTracking/canLookUp(_:)`` says, there is no answer, and nothing
    /// is to be taken. Hand an answer to ``SessionStore/takeLookUp(_:for:)``.
    public func lookedUp(in tracker: any IssueTracking) async -> SessionIssue? {
        guard tracker.capabilities.contains(.lookUp), tracker.canLookUp(key) else { return nil }
        let found: Issue?
        do {
            found = try await tracker.issue(for: key)
        } catch {
            // A tracker that cannot answer says nothing about the key.
            return nil
        }
        guard let found else {
            var answer = self
            answer.isNotFound = true
            return answer
        }
        return SessionIssue(
            key: key, title: IssueReport.shownTitle(found.title), address: found.webAddress, origin: origin,
        )
    }
}

/// The issues of one session: the one it works on now, if any, and those it
/// worked on before, newest first, with no key twice.
public struct SessionIssues: Codable, Equatable, Sendable {
    /// How many earlier issues a session keeps.
    ///
    /// ponytail: a fixed number, so a row's list to pick from and
    /// ``SessionStore/fileName`` stay small. Make it larger if ten is too few.
    public static let earlierLimit = 10

    /// The issue the session works on, or `nil` for none.
    public private(set) var current: SessionIssue?
    /// The issues the session worked on before, newest first, without
    /// ``current``'s key.
    public private(set) var earlier: [SessionIssue] = []
    /// Whether ``current``, reported by the agent, took the place of an issue
    /// the owner chose, so the panel can say so.
    public private(set) var currentReplacedOwnersChoice = false

    /// No issue.
    public init() {}

    /// Whether there is no issue at all, current or earlier.
    public var isEmpty: Bool {
        current == nil && earlier.isEmpty
    }

    /// Makes the agent's `report` the current issue.
    ///
    /// A report of the key the owner chose changes nothing, and a report of
    /// the agent's own current key takes its new text. Any other key moves
    /// the current issue to the front of ``earlier``. When that one was the
    /// owner's, ``currentReplacedOwnersChoice`` says so.
    public mutating func take(_ report: IssueReport) {
        let issue = SessionIssue(key: report.key, title: report.title, address: report.address, origin: .agent)
        guard let current, current.key == issue.key else {
            let replacesOwnersChoice = current?.origin == .owner
            makeCurrent(issue)
            currentReplacedOwnersChoice = replacesOwnersChoice
            return
        }
        if current.origin == .agent {
            self.current = issue
        }
    }

    /// Makes `issue`, which the owner chose from a tracker or typed, the
    /// current issue, and moves the one before to the front of ``earlier``.
    /// An empty title counts as none.
    public mutating func choose(_ issue: Issue) {
        let title = issue.title.isEmpty ? nil : issue.title
        makeCurrent(SessionIssue(key: issue.key, title: title, address: issue.webAddress, origin: .owner))
    }

    /// Leaves the session without a current issue, and moves the one it had
    /// to the front of ``earlier``.
    public mutating func clear() {
        makeCurrent(nil)
    }

    /// Takes `answer`, a tracker's answer about ``current``, while ``current``
    /// still has its key. An answer marked ``SessionIssue/isNotFound`` marks
    /// it and changes nothing else. Any other clears the mark, and gives it
    /// the tracker's title and address, each when the tracker gave one. Who
    /// set the issue stays as it is.
    mutating func takeLookUp(_ answer: SessionIssue) {
        guard var issue = current, issue.key == answer.key else { return }
        issue.isNotFound = answer.isNotFound
        if !answer.isNotFound {
            issue.title = answer.title ?? issue.title
            issue.address = answer.address ?? issue.address
        }
        current = issue
    }

    /// Drops the oldest earlier issue for good and returns it, or `nil` when
    /// there is none.
    mutating func dropOldestEarlier() -> SessionIssue? {
        earlier.popLast()
    }

    /// Drops the current issue for good, without keeping it among the
    /// earlier ones, and returns it, or `nil` when there is none.
    mutating func dropCurrent() -> SessionIssue? {
        let dropped = current
        current = nil
        currentReplacedOwnersChoice = false
        return dropped
    }

    private mutating func makeCurrent(_ issue: SessionIssue?) {
        var keys: Set = issue.map { [$0.key] } ?? []
        let candidates = (current.map { [$0] } ?? []) + earlier
        earlier = Array(candidates.filter { keys.insert($0.key).inserted }.prefix(Self.earlierLimit))
        current = issue
        currentReplacedOwnersChoice = false
    }
}

/// The issues of sessions whose rows were dropped, or given another session
/// id by a `/clear` or a `/resume`, by their old session id, so a session
/// resumed later gets them back.
struct EndedIssues: Codable, Equatable, Sendable {
    /// How long issues are kept after their row went.
    static let keepingTime: TimeInterval = 7 * 24 * 60 * 60
    /// The most sessions whose issues are kept. The oldest go first.
    ///
    /// ponytail: a count, which keeps the memory small. The file's size is
    /// bounded on its own: ``SessionStore/fitFile()`` drops the oldest when
    /// the file would pass ``SessionStore/maximumFileSize``.
    static let limit = 200

    private struct Entry: Codable, Equatable {
        var issues: SessionIssues
        var since: Date
    }

    private var entries: [String: Entry] = [:]

    var isEmpty: Bool {
        entries.isEmpty
    }

    /// Keeps `issues`, the issues of the session `id` whose row went at
    /// `time`, unless there are none.
    mutating func remember(_ issues: SessionIssues?, of id: String, since time: Date) {
        guard let issues, !issues.isEmpty else { return }
        entries[id] = Entry(issues: issues, since: time)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.since < $1.value.since }) {
            entries[oldest.key] = nil
        }
    }

    /// The issues kept for the session `id`, which are no longer kept, or
    /// `nil` when there are none.
    mutating func take(_ id: String) -> SessionIssues? {
        entries.removeValue(forKey: id)?.issues
    }

    /// Drops the issues kept for ``keepingTime`` or longer at `now`.
    mutating func dropExpired(at now: Date) {
        entries = entries.filter { now.timeIntervalSince($0.value.since) < Self.keepingTime }
    }

    /// Drops the oldest entries until those dropped took at least `bytes` of
    /// `encoder`'s text, or none is left.
    mutating func dropOldest(worth bytes: Int, in encoder: JSONEncoder) {
        var freed = 0
        for (id, entry) in entries.sorted(by: { $0.value.since < $1.value.since }) where freed < bytes {
            entries[id] = nil
            freed += encodedSize(of: entry, key: id, in: encoder)
        }
    }
}

/// About how many bytes leaving `value`, under `key`, out of `encoder`'s text
/// saves. Only a guide to how much to drop at once: ``SessionStore/fitFile()``
/// encodes again to check.
private func encodedSize(of value: some Encodable, key: String, in encoder: JSONEncoder) -> Int {
    // What cannot be encoded counts as nothing, so more is dropped before the next check, never less.
    let value = (try? encoder.encode(value))?.count ?? 0
    let key = (try? encoder.encode(key))?.count ?? 0
    // The colon after the key, and the comma between entries.
    return key + value + 2
}

public extension SessionStore {
    /// Makes `issue`, which the owner chose, the current issue of the session
    /// `id`. Nothing happens when there is no such session.
    mutating func choose(_ issue: Issue, for id: AgentSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        var issues = sessions[index].issues ?? SessionIssues()
        issues.choose(issue)
        sessions[index].issues = issues
    }

    /// Takes the current issue of the session `id` off, as the owner asked,
    /// and keeps it first among the earlier ones. Nothing happens when there
    /// is no such session, or it has no issue.
    mutating func clearIssue(of id: AgentSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].issues?.clear()
    }

    /// Takes `answer`, the answer ``SessionIssue/lookedUp(in:)`` gave about
    /// the current issue of the session `id`, while that issue still has the
    /// key it was asked about: a mark of "not found", or the tracker's title
    /// and address. Nothing happens when there is no such session. A lookup
    /// that gave no answer has nothing to hand over.
    mutating func takeLookUp(_ answer: SessionIssue, for id: AgentSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].issues?.takeLookUp(answer)
    }

    /// Drops the issues that would take ``fileName`` past
    /// ``maximumFileSize``, and returns the file's text, which
    /// ``save(in:)`` writes.
    ///
    /// Issues go in this order, each step only once the one before has
    /// nothing left: those kept for ended sessions, oldest first; then the
    /// earlier issues of live sessions, oldest first; then their current
    /// issues. Within a step, the session whose last activity is oldest goes
    /// first. Sessions themselves are never dropped, so only rows that pass
    /// the limit with no issue at all, which no issue can cause, still would.
    @discardableResult
    mutating func fitFile() throws -> Data {
        let encoder = JSONEncoder()
        var text = try encoder.encode(self)
        while text.count > Self.maximumFileSize, dropIssues(worth: text.count - Self.maximumFileSize, in: encoder) {
            text = try encoder.encode(self)
        }
        return text
    }
}

extension SessionStore {
    /// Drops issues in the order ``fitFile()`` names until those dropped took
    /// at least `bytes` of `encoder`'s text, or the step runs out. Returns
    /// `false` when there was no issue left to drop.
    private mutating func dropIssues(worth bytes: Int, in encoder: JSONEncoder) -> Bool {
        guard endedIssues.isEmpty else {
            endedIssues.dropOldest(worth: bytes, in: encoder)
            return true
        }
        let oldestFirst = sessions.indices.sorted { sessions[$0].lastActivity < sessions[$1].lastActivity }
        let steps: [(inout SessionIssues) -> SessionIssue?] = [{ $0.dropOldestEarlier() }, { $0.dropCurrent() }]
        for drop in steps {
            var freed = 0
            var dropped = false
            for index in oldestFirst {
                while freed < bytes, var issues = sessions[index].issues, let issue = drop(&issues) {
                    sessions[index].issues = issues.isEmpty ? nil : issues
                    freed += encodedSize(of: issue, key: "", in: encoder)
                    dropped = true
                }
            }
            if dropped {
                return true
            }
        }
        return false
    }

    /// The issues of sessions whose rows went, kept as `nil` when there are
    /// none, so a file without any reads and writes as before.
    var endedIssues: EndedIssues {
        get { storedEndedIssues ?? EndedIssues() }
        set { storedEndedIssues = newValue.isEmpty ? nil : newValue }
    }

    /// Sets or clears the issue of the session the report `event` names, or
    /// sets its topic, when that session runs in `processID`, the `claude`
    /// process that sent it. A report for a session the store does not know
    /// changes nothing.
    mutating func takeReport(_ event: HookEvent, from processID: Int32) {
        guard let index = sessions.firstIndex(where: { $0.id == event.sessionID && $0.processID == processID }) else {
            return
        }
        guard event.name != HookEvent.topicReportName else {
            sessions[index].topic = event.topic
            return
        }
        var issues = sessions[index].issues ?? SessionIssues()
        if let report = event.issue {
            issues.take(report)
        } else {
            issues.clear()
        }
        sessions[index].issues = issues.isEmpty ? nil : issues
    }

    /// Gives the row of `processID` the session id of `event`, a
    /// `SessionStart` after a `/clear` or a `/resume` in that process, so
    /// one tab keeps one row, in its place.
    ///
    /// The row's issues are kept by its old id. After a `/clear` it keeps its
    /// earlier issues and has no current one. After a `/resume` it takes the
    /// issues kept for the resumed session, or none. Either way it has no
    /// topic until its agent reports one. When the resumed
    /// session has a row already, as when it is open in another tab too,
    /// that row takes this process, and this one goes.
    mutating func keepRow(of processID: Int32, goingOnWith event: HookEvent, at now: Date) {
        guard let old = sessions.firstIndex(where: { $0.processID == processID && $0.id != event.sessionID }) else {
            return
        }
        endedIssues.remember(sessions[old].issues, of: sessions[old].id, since: now)
        guard !sessions.contains(where: { $0.id == event.sessionID }) else {
            sessions.remove(at: old)
            return
        }
        sessions[old].id = event.sessionID
        sessions[old].topic = nil
        if event.source == "clear" {
            sessions[old].issues?.clear()
        } else {
            sessions[old].issues = endedIssues.take(event.sessionID)
        }
    }
}
