import Foundation
import Observation

/// What one tracker part of the issue picker holds.
public enum IssueLoad: Sendable {
    /// The tracker was asked, and has not answered yet.
    case loading
    /// The tracker's issues, their titles held to the agent's rule.
    case loaded([Issue])
    /// The tracker failed, for this reason.
    case failed(any Error)
}

/// The list to pick an issue from, for a session, and later for a block or
/// an entry.
///
/// With nothing typed it lists the current issue's actions: opening its
/// address, only when it is `https`, and taking it off. Then the earlier
/// issues, then the tracker's issues assigned to the user. With text typed,
/// it first offers to use the key the text names, then the earlier and the
/// assigned issues whose key or title holds the text, then what the tracker
/// finds for it. An own task's key is its identifier, which nobody types, so
/// in every picker an own task matches by its title alone. An issue shows
/// once, in its first part, and the current one never shows as an issue. A
/// part with nothing left is left out, unless it is the tracker's and is
/// loading or failed. For a tracker whose issues nobody names by a typed
/// key, as own tasks, see ``TrackerKind/hasTypedKeys``, typed text is never
/// offered as a key: it is searched for, a key or an address too, and what
/// the tracker finds shows whole, as it matches more than the picker sees,
/// such as a task's reference.
///
/// A slow or failing tracker never holds the list back: each tracker part
/// keeps its own state, and the rest shows at once. Nothing reads the clock
/// but the pause before a search, on the clock it is given.
@MainActor
@Observable
public final class IssuePicker {
    /// A part of the list.
    public enum Section: Hashable, Sendable {
        /// The current issue's actions.
        case current
        /// The issues there were before.
        case earlier
        /// The tracker's issues assigned to the user.
        case assigned
        /// What the tracker finds for the typed text.
        case found
        /// The open own tasks of ``IssuePicker/taskProject`` whose title or
        /// reference holds the typed text, see ``OwnTaskList/matches(_:search:)``.
        case tasks
    }

    /// One line of the list.
    public enum Row: Hashable, Sendable {
        /// The name of a part.
        case heading(Section)
        /// Opens the current issue, `key`, at `address` in the browser.
        case open(key: String, address: URL)
        /// Takes the current issue, `key`, off.
        case takeOff(key: String)
        /// Uses the issue the typed text names by its key: the one the
        /// picker lists with that key, with its title and address, or else
        /// the key alone, with the typed address when there was one.
        case use(Issue)
        /// An issue to choose.
        case issue(Issue)
        /// The tracker part is waiting for the tracker.
        case loading(Section)
        /// The tracker part failed, see ``IssuePicker/error(of:)``.
        case failed(Section)
        /// Nothing matches the typed text.
        case noMatch
        /// Nothing is typed, and there is no issue at all to choose.
        case noIssues
        /// Opens the New task page, see ``IssuePicker/choose(_:)``. The last
        /// line while the picker has a ``IssuePicker/taskProject``.
        case newTask

        /// Whether the line does something when it is taken, so the arrow
        /// keys stop on it. Headings and status lines do nothing.
        public var isChoosable: Bool {
            switch self {
            case .open, .takeOff, .use, .issue, .newTask: true
            case .heading, .loading, .failed, .noMatch, .noIssues: false
            }
        }
    }

    /// Why the New task page's Add made no task.
    public enum NewTaskRefusal: Equatable, Sendable {
        /// The title is blank, see ``OwnTaskError/emptyTitle``.
        case emptyTitle
        /// The store could not save the task.
        case notSaved
    }

    /// What the New task page holds, see ``IssuePicker/newTask``.
    public struct NewTask: Equatable, Sendable {
        /// The title, which opens as the typed text.
        public var title: String
        /// The reference, which opens empty.
        public var reference = ""
        /// Why the latest Add made no task, or `nil`.
        public internal(set) var refusal: NewTaskRefusal?
    }

    /// The tracker of the project an issue is picked for.
    public struct Tracker: Sendable {
        /// The account's name, as "Found in" says it.
        public let name: String
        /// The tracker's kind, whose words its errors take.
        public let kind: TrackerKind
        /// The adapter, or why it could not be made, such as a sign-in that
        /// is missing from the Keychain.
        public let adapter: Result<any IssueTracking, any Error>

        /// The tracker of the account named `name`, of `kind`, reached through `adapter`.
        public init(name: String, kind: TrackerKind, adapter: Result<any IssueTracking, any Error>) {
            self.name = name
            self.kind = kind
            self.adapter = adapter
        }
    }

    /// How long typing pauses before the tracker is asked, by default.
    public static let defaultSearchPause = Duration.milliseconds(300)

    /// What the issue is picked for, such as the session's project.
    public let title: String
    /// The current issue, or `nil` for none.
    public let current: Issue?
    /// The issues there were before, newest first.
    public let earlier: [Issue]
    /// The tracker of the project, or `nil` for none.
    public let tracker: Tracker?
    /// Whether it offers issues to choose. Without, it lists only the
    /// current issue's actions, and typed text changes nothing, as for a
    /// project whose time is not tracked, see ``Issue/isOffered(for:)``.
    public let offersIssues: Bool
    /// The project whose open own tasks it lists, in their own part after
    /// the tracker's, and which "New task…" adds a task to. `nil` when it
    /// lists no task: for a project that does not use own tasks, and when it
    /// offers no issues.
    public let taskProject: Project?
    /// The New task page, which shows in place of the list while it is not
    /// `nil`, see ``choose(_:)``.
    public var newTask: NewTask?

    /// The typed text. A change selects the first line again.
    public var text = "" {
        didSet {
            if text != oldValue {
                found = nil
                selected = nil
            }
        }
    }

    /// The tracker's issues assigned to the user, or `nil` before they are asked for.
    public private(set) var assigned: IssueLoad?
    /// What the tracker found for the typed text, or `nil` before it is asked.
    public private(set) var found: IssueLoad?
    /// The line chosen with the arrow keys, or `nil` for the first.
    private var selected: Row?

    /// The open own tasks of ``taskProject``, by title.
    private let tasks: [OwnTask]
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let searchPause: Duration

    /// A picker for `title`, with the `current` issue, the `earlier` ones and
    /// the project's `tracker`, which waits `searchPause` on `clock` before
    /// it asks the tracker about typed text. Unless it `offersIssues`, it
    /// keeps neither the earlier issues nor the tracker. It lists the open
    /// own tasks of `taskProject` while that project uses own tasks, see
    /// ``Project/openTasks``, and it offers issues.
    ///
    /// A tracker whose adapter could not be made shows its error where the
    /// issues assigned to the user would be.
    public init(
        title: String, current: Issue?, earlier: [Issue], tracker: Tracker?, clock: any Clock<Duration>,
        searchPause: Duration = defaultSearchPause, offersIssues: Bool = true,
        taskProject: Project? = nil,
    ) {
        self.title = title
        self.current = current
        self.earlier = offersIssues ? earlier : []
        self.tracker = offersIssues ? tracker : nil
        self.offersIssues = offersIssues
        self.taskProject = offersIssues && taskProject?.usesOwnTasks == true ? taskProject : nil
        tasks = self.taskProject?.openTasks ?? []
        self.clock = clock
        self.searchPause = searchPause
        if case let .failure(error)? = self.tracker?.adapter {
            assigned = .failed(error)
        }
    }

    /// Whether the tracker can search by text, so the field says so.
    public var canSearch: Bool {
        adapter?.capabilities.contains(.search) == true
    }

    /// The lines for the typed text, in order.
    public var rows: [Row] {
        let typed = offersIssues ? typedText : ""
        var rows: [Row] = []
        var shown: Set<String> = current.map { [$0.key] } ?? []
        func add(_ section: Section, _ issues: [Issue]) {
            let isMatched = section == .found && !hasTypedKeys
            let left = issues.filter { issue in
                (isMatched || Self.issue(issue, matches: typed)) && shown.insert(issue.key).inserted
            }
            if !left.isEmpty {
                rows += [.heading(section)] + left.map(Row.issue)
            }
        }
        func add(_ section: Section, _ load: IssueLoad?) {
            switch load {
            case nil, .loading?: rows += [.heading(section), .loading(section)]
            case .failed?: rows += [.heading(section), .failed(section)]
            case let .loaded(issues)?: add(section, issues)
            }
        }
        if typed.isEmpty, let current {
            rows.append(.heading(.current))
            if let address = current.browserAddress {
                rows.append(.open(key: current.key, address: address))
            }
            rows.append(.takeOff(key: current.key))
        } else if hasTypedKeys, let issue = Self.typedIssue(typed) {
            shown.insert(issue.key)
            rows.append(.use(knownIssue(issue.key) ?? issue))
        }
        add(.earlier, earlier)
        if listsAssigned {
            add(.assigned, assigned)
        }
        if !typed.isEmpty, canFind(typed) {
            add(.found, found)
        }
        let tasks = tasks.filter { OwnTaskList.matches($0, search: typed) && shown.insert($0.issue.key).inserted }
        if !tasks.isEmpty {
            rows += [.heading(.tasks)] + tasks.map { .issue($0.issue) }
        }
        if rows.isEmpty {
            rows.append(typed.isEmpty ? .noIssues : .noMatch)
        }
        if taskProject != nil {
            rows.append(.newTask)
        }
        return rows
    }

    /// Why the tracker part `section` failed, or `nil` when it did not.
    public func error(of section: Section) -> (any Error)? {
        switch section {
        case .assigned: if case let .failed(error)? = assigned {
                return error
            }
        case .found: if case let .failed(error)? = found {
                return error
            }
        case .current, .earlier, .tasks: break
        }
        return nil
    }

    /// The line Return takes: the one chosen with the arrow keys while it is
    /// listed, otherwise the first that does something. `nil` when none does.
    public var selectedRow: Row? {
        let choosable = rows.filter(\.isChoosable)
        return selected.flatMap { choosable.contains($0) ? $0 : nil } ?? choosable.first
    }

    /// Moves the selection by `step` lines that do something, over headings
    /// and status lines, and stops at either end.
    public func moveSelection(by step: Int) {
        let choosable = rows.filter(\.isChoosable)
        guard !choosable.isEmpty else { return }
        let index = selectedRow.flatMap(choosable.firstIndex(of:)) ?? 0
        selected = choosable[min(max(index + step, 0), choosable.count - 1)]
    }

    /// Asks the tracker for the issues assigned to the user, when the picker
    /// shows. Asks once: cancelled before the answer, it keeps nothing, and
    /// the next run asks again.
    public func loadAssigned() async {
        guard case .none = assigned, listsAssigned, let adapter else { return }
        assigned = .loading
        do {
            assigned = try await .loaded(adapter.myIssues().map(\.withCheckedTitle))
        } catch {
            assigned = error is CancellationError || Task.isCancelled ? nil : .failed(error)
        }
    }

    /// Asks the tracker about the typed text once typing has paused, and
    /// keeps the answer while the text is still the same. A key or an
    /// address is looked up, any other text searched for.
    ///
    /// Run it after each change of ``text``, cancelling the run before, as a
    /// view's `task(id:)` does: a cancelled run asks nothing more and keeps nothing.
    public func search() async {
        let text = typedText
        guard !text.isEmpty, canFind(text), let adapter else { return }
        do {
            try await clock.sleep(for: searchPause)
        } catch {
            // Cancelled: the text changed, and a newer run asks about it.
            return
        }
        let answer: IssueLoad
        do {
            let issues = looksUp(text)
                ? try await adapter.issue(for: text).map { [$0] } ?? []
                : try await adapter.search(text)
            answer = .loaded(issues.map(\.withCheckedTitle))
        } catch {
            answer = .failed(error)
        }
        guard !Task.isCancelled, typedText == text else { return }
        found = answer
    }

    /// The issue `text` names by its key: a key such as `ACM-412`, taken in
    /// capitals, or `#31`, or an `https` address whose path holds such a
    /// key, which goes with it. `nil` for any other text, which the tracker
    /// searches for.
    public static func typedIssue(_ text: String) -> Issue? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let key = key(in: text) {
            return Issue(trackerKind: nil, key: key, title: "")
        }
        guard let address = IssueReport.address(from: text) else { return nil }
        // ponytail: the last part of the path that reads as a key, as Jira's
        // `/browse/ACM-412`. An address that holds its key otherwise, as
        // Trello's card addresses do, offers none, and its tracker finds it.
        let key = address.pathComponents.reversed().lazy.compactMap(Self.key(in:)).first
        return key.map { Issue(trackerKind: nil, key: $0, title: "", webAddress: address) }
    }

    // MARK: - Private

    /// The issue with `key` that the picker has, so a typed key keeps its
    /// title and address: the current one, an earlier one, or the tracker's.
    private func knownIssue(_ key: String) -> Issue? {
        var known = (current.map { [$0] } ?? []) + earlier
        for case let .loaded(issues)? in [assigned, found] {
            known += issues
        }
        return known.first { $0.key == key }
    }

    private var typedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The adapter, when it could be made.
    private var adapter: (any IssueTracking)? {
        guard case let .success(adapter)? = tracker?.adapter else { return nil }
        return adapter
    }

    /// Whether the list has the tracker's part of issues assigned to the
    /// user: when it can list them, or when its adapter could not be made.
    private var listsAssigned: Bool {
        tracker != nil && adapter?.capabilities.contains(.listMyIssues) ?? true
    }

    /// Whether the tracker can answer about `text`: look it up when it is a
    /// key or an address, otherwise search for it.
    private func canFind(_ text: String) -> Bool {
        adapter?.capabilities.contains(looksUp(text) ? .lookUp : .search) == true
    }

    /// Whether people name the issues by typed keys: with no tracker, or
    /// one whose ``TrackerKind/hasTypedKeys``.
    private var hasTypedKeys: Bool {
        tracker?.kind.hasTypedKeys ?? true
    }

    /// Whether `text` is looked up rather than searched for: a key or an
    /// address, for a tracker whose issues are named by typed keys.
    private func looksUp(_ text: String) -> Bool {
        hasTypedKeys && Self.isReference(text)
    }

    /// Whether `text` names an issue, by its key or by an address, rather
    /// than words to search for.
    private static func isReference(_ text: String) -> Bool {
        typedIssue(text) != nil || IssueReport.address(from: text) != nil
    }

    /// `text` as a key: `ACM-412` in capitals, or `#31`, no longer than a
    /// report's key may be. `nil` for anything else. The command bar reads
    /// its keys with it too.
    nonisolated static func key(in text: String) -> String? {
        guard text.utf8.count <= IssueReport.maximumKeyLength else { return nil }
        if text.wholeMatch(of: /#[0-9]+/) != nil {
            return text
        }
        return text.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*-[0-9]+/) == nil ? nil : text.uppercased()
    }

    /// Whether `issue`'s title or key holds `text`, in any case. Every issue
    /// matches empty text. An own task matches by its title alone, in every
    /// picker, since its key is its identifier, which nobody types.
    private static func issue(_ issue: Issue, matches text: String) -> Bool {
        text.isEmpty || issue.title.localizedStandardContains(text)
            || issue.trackerKind != .ownTasks && issue.key.localizedStandardContains(text)
    }
}
