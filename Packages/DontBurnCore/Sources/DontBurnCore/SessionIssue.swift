import Foundation

// A session's agent tells the app which issue it works on with the hook
// tool's `issue` command. Any local process can run that command, so a report
// is only ever a label on a session: it starts nothing, sends nothing to a
// tracker and opens no address.

/// Why an issue report was refused.
public enum IssueReportError: Error, Equatable, Sendable {
    /// The key is empty, longer than ``IssueReport/maximumKeyLength``, or
    /// holds a character other than an ASCII letter, a digit or one of `-_#./`.
    case key
    /// The title is longer than ``IssueReport/maximumTitleLength`` once
    /// trimmed, or holds a control character.
    case title
    /// The address is not an `https` address with a host and without a user
    /// name, or is longer than ``IssueReport/maximumAddressLength``.
    case address
}

/// An issue as a session's agent reports it from outside the app, checked
/// before it is trusted.
///
/// The hook tool checks it before it sends the report, and the app checks it
/// again when it decodes the report, so both refuse the same.
public struct IssueReport: Codable, Equatable, Sendable {
    /// The longest key, in characters.
    public static let maximumKeyLength = 40
    /// The longest title once trimmed, in Unicode scalars, so a title of
    /// combining marks counts every mark.
    public static let maximumTitleLength = 255
    /// The longest address, in bytes of UTF-8.
    public static let maximumAddressLength = 2048
    private static let keyPunctuation: Set<Character> = ["-", "_", "#", ".", "/"]
    /// The marks that reorder text from right to left, so a title could read
    /// as something other than it is.
    private static let directionMarks = Set<UInt32>([0x061C, 0x200E, 0x200F])
        .union(0x202A ... 0x202E).union(0x2066 ... 0x2069)

    /// The issue's key in its tracker, such as `ACM-412`.
    public let key: String
    /// The issue's title as the agent gave it, trimmed, or `nil` for none.
    /// Plain text, never markup.
    public let title: String?
    /// The issue's `https` address as the agent gave it, or `nil` for none.
    public let address: URL?

    enum CodingKeys: String, CodingKey {
        case key, title
        case address = "url"
    }

    /// The issue `key`, with `title` and `address` when the agent gave them.
    ///
    /// Throws the ``IssueReportError`` of the first part that is refused, in
    /// the order key, title, address. An empty title counts as none.
    public init(key: String, title: String? = nil, address: String? = nil) throws(IssueReportError) {
        guard key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) || Self.keyPunctuation.contains($0) }),
              (1 ... Self.maximumKeyLength).contains(key.count)
        else { throw .key }
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let title {
            guard title.unicodeScalars.count <= Self.maximumTitleLength,
                  !title.unicodeScalars.contains(where: Self.isControl)
            else { throw .title }
        }
        self.key = key
        self.title = title?.isEmpty == false ? title : nil
        self.address = try address.map(Self.checkedAddress)
    }

    /// The report in `decoder`, checked as ``init(key:title:address:)``
    /// checks it, so a report the app receives is refused as the tool refuses it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            key: container.decode(String.self, forKey: .key),
            title: container.decodeIfPresent(String.self, forKey: .title),
            address: container.decodeIfPresent(String.self, forKey: .address),
        )
    }

    /// Writes the report as ``init(from:)`` reads it, with the address as text.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(address?.absoluteString, forKey: .address)
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: true
        default: directionMarks.contains(scalar.value)
        }
    }

    private static func checkedAddress(_ text: String) throws(IssueReportError) -> URL {
        // A user name before the host can make an address read as another host's.
        guard text.utf8.count <= maximumAddressLength,
              let address = URL(string: text, encodingInvalidCharacters: false),
              address.scheme?.lowercased() == "https", address.host()?.isEmpty == false,
              address.user() == nil, address.password() == nil
        else { throw .address }
        return address
    }
}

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

    /// This issue as `tracker` knows it, for a session whose project has a
    /// tracker connected.
    ///
    /// When the tracker finds the key, its title and address replace these.
    /// When it knows no such issue, the issue keeps its text and is marked
    /// ``isNotFound``. When it fails, or cannot look issues up, the issue
    /// comes back as it is, with no mark. Hand the answer to
    /// ``SessionStore/takeLookUp(_:for:)``.
    public func lookedUp(in tracker: any IssueTracking) async -> SessionIssue {
        guard tracker.capabilities.contains(.lookUp) else { return self }
        var answer = self
        do {
            if let found = try await tracker.issue(for: key) {
                answer.title = found.title
                answer.address = found.webAddress
                answer.isNotFound = false
            } else {
                answer.isNotFound = true
            }
        } catch {
            // A tracker that cannot answer says nothing about the key, so the agent's text stays, unmarked.
            return self
        }
        return answer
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
    public mutating func choose(_ issue: Issue) {
        makeCurrent(SessionIssue(key: issue.key, title: issue.title, address: issue.webAddress, origin: .owner))
    }

    /// Leaves the session without a current issue, and moves the one it had
    /// to the front of ``earlier``.
    public mutating func clear() {
        makeCurrent(nil)
    }

    /// Takes the title, the address and the mark of `answer`, a tracker's
    /// answer about ``current``, while ``current`` still has its key. Who set
    /// the issue stays as it is.
    mutating func takeLookUp(_ answer: SessionIssue) {
        guard current?.key == answer.key else { return }
        current?.title = answer.title
        current?.address = answer.address
        current?.isNotFound = answer.isNotFound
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
    /// ponytail: a count, not a size. With titles and addresses of a usual
    /// length it keeps ``SessionStore/fileName`` far below
    /// ``SessionStore/maximumFileSize``, but sessions that all hold the
    /// longest ones could pass it, and the file would then load empty. Count
    /// bytes if that ever matters.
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
}

public extension SessionStore {
    /// Makes `issue`, which the owner chose, the current issue of the session
    /// `id`. Nothing happens when there is no such session.
    ///
    /// Card #108 calls it from the panel. Until then only the tests do.
    mutating func choose(_ issue: Issue, for id: AgentSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        var issues = sessions[index].issues ?? SessionIssues()
        issues.choose(issue)
        sessions[index].issues = issues
    }

    /// Takes `answer`, ``SessionIssue/lookedUp(in:)`` of the current issue
    /// of the session `id`, while that issue still has the key it was asked
    /// about. Nothing happens when there is no such session.
    mutating func takeLookUp(_ answer: SessionIssue, for id: AgentSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].issues?.takeLookUp(answer)
    }
}

extension SessionStore {
    /// The issues of sessions whose rows went, kept as `nil` when there are
    /// none, so a file without any reads and writes as before.
    var endedIssues: EndedIssues {
        get { storedEndedIssues ?? EndedIssues() }
        set { storedEndedIssues = newValue.isEmpty ? nil : newValue }
    }

    /// Sets or clears the issue of the session the report `event` names,
    /// when that session runs in `processID`, the `claude` process that sent
    /// it. A report for a session the store does not know changes nothing.
    mutating func takeReport(_ event: HookEvent, from processID: Int32) {
        guard let index = sessions.firstIndex(where: { $0.id == event.sessionID && $0.processID == processID }) else {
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
    /// issues kept for the resumed session, or none. When the resumed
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
        if event.source == "clear" {
            sessions[old].issues?.clear()
        } else {
            sessions[old].issues = endedIssues.take(event.sessionID)
        }
    }
}
