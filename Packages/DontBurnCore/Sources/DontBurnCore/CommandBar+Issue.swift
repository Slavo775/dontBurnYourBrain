import Foundation

/// An issue's key typed after a start in the command bar, and the project
/// it names, or why it names none, or an own task the bar names. The bar
/// asks no tracker: a key that fits is saved as the project's tracker's
/// issue, see ``Issue/linkable(for:)``.
///
/// Only Jira is read. A whole key, such as `ACM-412` in any case, fits the
/// workspace's one tracked Jira project that is not archived and whose
/// ``SchemaV16/Project/trackerScope`` is the part before the dash, without
/// regard to case. A bare number, such as `412`, fits only when the
/// workspace has exactly one such project and it has a scope, which goes
/// before the number: `ACM-412`. Anything else is refused with its reason.
/// Trello's `#31` is not read.
public enum BarIssue: Equatable {
    /// The key, in capitals, on the project whose tracker it comes from.
    case key(String, project: Project)
    /// A typed key that fits no project of the workspace, and why.
    case refused(BarRefusal)
    /// An open own task the typed text names, on its project, see
    /// ``BarCommand/addingTaskStarts(for:in:open:to:dayOff:)``. Only the
    /// command bar reads one.
    case task(OwnTask)
    /// An open issue of a tracker that gives them all, which the typed text
    /// names, on the project that takes its issues from there, see
    /// ``OpenIssueList``. Only the command bar reads one.
    case open(Issue, project: Project)

    /// The project and the issue a start on it names, or `nil` for a
    /// refused key. A typed key is an issue typed by hand on its project,
    /// saved as the project's tracker's issue without asking the tracker. An
    /// own task is the task, on its project.
    public var named: (project: Project?, issue: Issue)? {
        switch self {
        case let .key(key, project): (project, Issue(trackerKind: nil, key: key, title: ""))
        case let .task(task): (task.project, task.issue)
        case let .open(issue, project): (project, issue)
        case .refused: nil
        }
    }

    /// Why the key fits no project, or `nil` when it fits one.
    public var refusal: BarRefusal? {
        if case let .refused(refusal) = self {
            refusal
        } else {
            nil
        }
    }

    /// `typed` read against a workspace's tracked Jira `projects`, or `nil`
    /// when a key made from a number would be longer than a key may be,
    /// so the number is no key.
    init?(_ typed: TypedKey, among projects: [Project]) {
        switch typed {
        case let .whole(key):
            let prefix = String(key.prefix { $0 != "-" })
            let fitting = projects.filter { $0.trackerScope?.caseInsensitiveCompare(prefix) == .orderedSame }
            if fitting.count == 1, let project = fitting.first {
                self = .key(key, project: project)
            } else {
                self = .refused(fitting.isEmpty ? .noProject(prefix: prefix) : .severalProjects(prefix: prefix))
            }
        case let .number(number):
            guard projects.count == 1, let project = projects.first else {
                self = .refused(projects.isEmpty ? .noJiraProject : .severalJiraProjects)
                return
            }
            guard let scope = project.trackerScope, !scope.isBlank else {
                self = .refused(.noScope(project: project.name))
                return
            }
            guard let key = IssuePicker.key(in: "\(scope)-\(number)") else { return nil }
            self = .key(key, project: project)
        }
    }
}

/// A key as typed in the command bar's last word.
enum TypedKey {
    /// A whole key, such as `ACM-412`, in capitals.
    case whole(String)
    /// A bare number, such as `412`, in ASCII digits.
    case number(String)

    /// `word` as a key, or `nil` when it is neither a whole key, as
    /// ``IssuePicker/key(in:)`` reads one, nor a bare number. `#31` is none.
    init?(_ word: String) {
        if word.wholeMatch(of: /[0-9]+/) != nil {
            self = .number(word)
        } else if let key = IssuePicker.key(in: word), !key.hasPrefix("#") {
            self = .whole(key)
        } else {
            return nil
        }
    }
}

/// One way to read the words typed for a start: a workspace's name, then a
/// length, then an issue's key, each but the name left out when not typed.
struct BarReading {
    /// The words that name the workspace, joined by single spaces.
    let name: String
    /// The typed length, or `nil` for the workspace's default length.
    var minutes: Int?
    /// The typed key, or `nil` for none.
    var key: TypedKey?
    /// Whether the key is a number right after a length in hours alone, as
    /// in `2h 412`, which also reads as one length of hours and minutes.
    var followsHours = false

    /// Every reading of `words`, the longest name first, and for one name a
    /// key before a length.
    ///
    /// When `readingKeys`, the last word may be a key: a whole key with or
    /// without a length before it, as `ac ACM-412` and `ac 2h ACM-412`, and
    /// a bare number only after a length, as `ac 2h 412`. Without it, keys
    /// are not read at all, and the readings are the name and its length alone.
    static func all(of words: [String], readingKeys: Bool) -> [Self] {
        var readings = [Self(name: words.joined(separator: " "))]
        let key = readingKeys ? words.last.flatMap(TypedKey.init) : nil
        // The name keeps at least one word, and a length is at most two.
        for count in 1 ..< min(4, words.count) {
            let name = words.dropLast(count).joined(separator: " ")
            let tail = Array(words.suffix(count))
            if let key, let reading = keyed(key, after: Array(tail.dropLast()), name: name) {
                readings.append(reading)
            }
            if count <= 2, let minutes = BarCommand.length(of: tail) {
                readings.append(Self(name: name, minutes: minutes))
            }
        }
        return readings
    }

    /// `key` after the `length` words, for a workspace named `name`, or `nil`
    /// when the words before the key are no length, or a number has none.
    private static func keyed(_ key: TypedKey, after length: [String], name: String) -> Self? {
        guard !length.isEmpty else {
            guard case .whole = key else { return nil }
            return Self(name: name, key: key)
        }
        guard let minutes = BarCommand.length(of: length) else { return nil }
        // Only these also read as one length, as `BarCommand.length(of:)` says.
        guard case .number = key, length.count == 1, length[0].wholeMatch(of: /\d+h/.asciiOnlyDigits()) != nil else {
            return Self(name: name, minutes: minutes, key: key)
        }
        return Self(name: name, minutes: minutes, key: key, followsHours: true)
    }

    /// The start this reading gives for `workspace`, whose name with single
    /// spaces is `workspaceName`, or `nil` when it does not fit it.
    ///
    /// It fits when the workspace's name begins with ``name``, without regard
    /// to case. A number after a length in hours stays minutes, as `1h 30`
    /// always does, when it is under 60, or when the workspace has no
    /// tracked Jira project, so `gl 2h 412` is 8 h 52 min there.
    func start(of workspace: Workspace, named workspaceName: String) -> BarCommand? {
        guard workspaceName.range(of: name, options: [.anchored, .caseInsensitive]) != nil else { return nil }
        guard let key else { return .start(workspace, minutes: minutes) }
        let projects = workspace.trackedJiraProjects
        if followsHours, case let .number(number) = key, projects.isEmpty || Int(number).map({ $0 < 60 }) == true {
            return nil
        }
        return BarIssue(key, among: projects).map { .start(workspace, minutes: minutes, issue: $0) }
    }
}

extension Workspace {
    /// The workspace's projects that a typed key can name: tracked, not
    /// archived, and with a Jira tracker account, in their order.
    var trackedJiraProjects: [Project] {
        ProjectRoster.offered(in: self).filter { $0.trackerAccount?.kind == .jira }
    }
}
