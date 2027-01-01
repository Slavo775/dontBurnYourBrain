import Foundation
import SwiftData

// Card #214: agent time without an issue is proposed under its summary, and a
// ticket number in the summary or the branch leads it to its place: an issue
// of the project's Jira, or an own task with that reference.

/// A ticket number found in agent time without an issue: a key such as
/// `GLX-130`, or a number such as `#123`.
public enum TicketNumber: Hashable, Sendable {
    /// A key: a letter, then letters or digits, `-` and digits, in capitals.
    case key(String)
    /// A number: its digits, without the `#`.
    case number(String)

    /// How it is written: `GLX-130`, or `#123`.
    public var text: String {
        switch self {
        case let .key(key): key
        case let .number(digits): "#\(digits)"
        }
    }

    /// The first number in `summary`, else in `branch`, or `nil` for none.
    ///
    /// A key or `#123` counts anywhere that no letter or digit stands right
    /// before or after it. In the branch, a number that starts its last
    /// part, after its last `/`, followed by `-`, `_` or nothing, counts as
    /// `#123` too, as `fix/123-login` holds it. In each text the first one wins.
    ///
    /// ponytail: a hyphenated word with a number, such as `utf-8`, reads as a
    /// key. Check the letters against the trackers' scopes if that misleads.
    public static func found(summary: String?, branch: String?) -> TicketNumber? {
        summary.flatMap { first(in: $0, leadingNumber: false) }
            ?? branch.flatMap { first(in: $0, leadingNumber: true) }
    }

    /// Whether it is a key of `project`'s tracker that keeps time, as
    /// `keepsTime` says: its letters are the project's scope, the Jira
    /// project key, in any case, or the project has no scope. For the Tasks
    /// app it is any task's number, such as `T-42`, because all of them begin
    /// with the same letter. `#123` never is.
    func isTrackerKey(of project: Project, keepsTime: (TrackerAccount) -> Bool) -> Bool {
        guard case let .key(key) = self, let account = project.trackerAccount, keepsTime(account) else { return false }
        guard account.kind != .tasksApp else { return TasksApp.key(in: key) != nil }
        guard let scope = project.trackerScope, !scope.isBlank else { return true }
        return key.split(separator: "-").first?.caseInsensitiveCompare(scope) == .orderedSame
    }

    /// Whether `reference` holds the number as a word of its own, in any
    /// case: a key with no letter or digit right before or after it, so
    /// `https://…/browse/MUL-1234` holds `MUL-1234` and `MUL-12345` does not,
    /// and a number's digits with no letter, digit or `-` before them and no
    /// letter or digit after, so `#123` and `…/issues/123` hold `#123`, and
    /// `GLX-123` does not.
    func isHeld(by reference: String) -> Bool {
        let (word, refused): (String, Set<Character>) = switch self {
        case let .key(key): (key, [])
        case let .number(digits): (digits, ["-"])
        }
        var from = reference.startIndex
        while let found = reference.range(of: word, options: .caseInsensitive, range: from ..< reference.endIndex) {
            if Self.standsAlone(found, in: reference, refusingBefore: refused) {
                return true
            }
            from = reference.index(after: found.lowerBound)
        }
        return false
    }

    /// The first number in `text`, with a branch's `leadingNumber` too.
    private static func first(in text: String, leadingNumber: Bool) -> TicketNumber? {
        let match = text.matches(of: /#([0-9]+)|[A-Za-z][A-Za-z0-9]*-[0-9]+/).first {
            standsAlone($0.range, in: text, refusingBefore: [])
        }
        let part = text.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        let bare = leadingNumber ? part.prefixMatch(of: /([0-9]+)(?:[-_]|$)/) : nil
        if let bare, match.map({ bare.range.lowerBound < $0.range.lowerBound }) ?? true {
            return .number(String(bare.output.1))
        }
        return match.map { match in
            match.output.1.map { .number(String($0)) } ?? .key(match.output.0.uppercased())
        }
    }

    /// Whether `range` of `text` has no letter or digit right before or
    /// after it, and none of `refused` right before it.
    private static func standsAlone(
        _ range: Range<String.Index>, in text: String, refusingBefore refused: Set<Character>,
    ) -> Bool {
        let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : nil
        let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
        let isWord = { (character: Character) in character.isLetter || character.isNumber }
        return !(before.map { isWord($0) || refused.contains($0) } ?? false) && !(after.map(isWord) ?? false)
    }
}

public extension ProposalID {
    /// What starts the key of a proposal of time without an issue under a
    /// summary, which no issue's key and no task's identifier holds.
    static let summaryPrefix = "summary:"
}

public extension ProposedTime {
    /// What a proposal's time is on.
    enum Subject {
        /// An issue of the project's tracker, by the proposal's key.
        case issue
        /// One of the project's own tasks, whose identifier is the proposal's key.
        case task(OwnTask)
        /// Work without an issue, under its summary or under none, with the
        /// ticket number found in it, which belongs nowhere, or none.
        case summary(String?, number: TicketNumber?)
    }

    /// What follows Accept on a proposal.
    enum AcceptStep: Equatable, Sendable {
        /// The time is stored at once, on its issue or own task.
        case store
        /// He is asked where the time goes, among the proposal's choices.
        case ask
        /// The picker of the project's issues opens at once, as the only
        /// choice. Going back from it, with Back or Escape, ends Accept and
        /// stores nothing.
        case pickIssue
    }

    /// Where Accept may put the time of a proposal under a summary.
    enum AcceptChoice: Hashable {
        /// The project's open task whose title is most like the summary.
        case suggested(OwnTask)
        /// A new task of the project, with this title and reference to start
        /// from: an own task, or, without own tasks, an issue its tracker creates.
        case newTask(title: String, reference: String)
        /// Another of the project's own tasks, from the picker.
        case otherTask
        /// An issue of the project's tracker, from the picker.
        case issue
    }

    /// Where a stretch's time is proposed in `project`: on its issue, or,
    /// without one, on the number its summary or branch holds, when it is a
    /// key of the project's tracker that keeps time, see
    /// ``TicketNumber/isTrackerKey(of:keepsTime:)``, or else the reference
    /// of one of its own tasks, the open ones first, then by title. Otherwise
    /// under its summary, compared trimmed, with its spaces collapsed and in
    /// any case, or under the number when it has no summary, or under none.
    internal static func place(
        of stretch: WorkStretch, in project: Project, keepsTime: (TrackerAccount) -> Bool,
    ) -> (key: String, subject: Subject) {
        if let key = stretch.issueKey {
            return (key, .issue)
        }
        let number = TicketNumber.found(summary: stretch.summary, branch: stretch.branch)
        if let number, number.isTrackerKey(of: project, keepsTime: keepsTime) {
            return (number.text, .issue)
        }
        if let number, project.usesOwnTasks, let task = project.ownTask(referencedBy: number) {
            return (task.issue.key, .task(task))
        }
        let words = stretch.summary?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let summary = words.flatMap { $0.isEmpty ? nil : $0 } ?? number?.text
        return (ProposalID.summaryPrefix + (summary?.lowercased() ?? ""), .summary(summary, number: number))
    }

    /// What Accept offers for time under `summary`, or under none, with
    /// `number` found in it, in `project`, in order: with own tasks, the
    /// open task most like the summary, see ``SchemaV16/Project/ownTask(like:)``,
    /// a new task with the summary as its title and the number as its
    /// reference, and another task; without them, the new task alone, when
    /// its tracker creates one, see ``TrackerCapability/createIssue``; then,
    /// when its tracker keeps time, an issue.
    internal static func choices(
        summary: String?, number: TicketNumber?, in project: Project, keepsTime: (TrackerAccount) -> Bool,
    ) -> [AcceptChoice] {
        var choices: [AcceptChoice] = []
        if project.usesOwnTasks {
            if let task = summary.flatMap(project.ownTask(like:)) {
                choices.append(.suggested(task))
            }
            choices += [.newTask(title: summary ?? "", reference: number?.text ?? ""), .otherTask]
        } else if project.trackerAccount?.kind.capabilities.contains(.createIssue) == true {
            choices.append(.newTask(title: summary ?? "", reference: number?.text ?? ""))
        }
        if project.trackerAccount.map(keepsTime) == true {
            choices.append(.issue)
        }
        return choices
    }
}

extension ProposedTime {
    /// The days `stretch` counts on at `now`, in `calendar`, each with the
    /// next one's midnight: each it has time in, and the one it began on even
    /// with none, as a cut one may have, in the last ``AgentTimeLog/keepingDays``
    /// days, but none of the `handled` ones.
    static func days(
        of stretch: WorkStretch, at now: Date, calendar: Calendar, leaving handled: Set<StretchDay>,
    ) -> [(day: Date, next: Date)] {
        let today = calendar.startOfDay(for: now)
        let oldest = oldestDay(now: now, calendar: calendar)
        var days: [(day: Date, next: Date)] = []
        var day = calendar.startOfDay(for: stretch.start)
        while day <= today, day <= stretch.start || day < stretch.end {
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let part = StretchDay(sessionID: stretch.sessionID, start: stretch.start, day: day)
            if day >= oldest, !handled.contains(part) {
                days.append((day, next))
            }
            day = next
        }
        return days
    }
}

/// Why a proposal was not accepted.
public enum ProposalError: Error, Equatable, Sendable {
    /// Time under a summary goes onto a task or an issue chosen for it, never onto the summary.
    case noPlaceChosen
}

public extension ProposedTime.Proposal {
    /// Makes an open task of the proposal's project named `title`, with
    /// `reference`, and accepts the proposal onto it, see
    /// ``accept(onto:in:)``. Throws ``OwnTaskError/emptyTitle`` for a blank
    /// title, and stores nothing then.
    @discardableResult
    func acceptIntoNewTask(title: String, reference: String, in context: ModelContext) throws -> OwnTask {
        let task = try OwnTaskRoster(context: context).create(title: title, reference: reference, in: project)
        try accept(onto: task.issue.key, in: context)
        return task
    }

    /// What follows Accept: storing at once when there is nothing to choose,
    /// the issue picker when an issue is the only choice, as in a project
    /// with Jira and no own tasks, and otherwise the question.
    var acceptStep: ProposedTime.AcceptStep {
        switch choices {
        case []: .store
        case [.issue]: .pickIssue
        default: .ask
        }
    }

    /// Whether the proposal lists before `other` in their project: issues
    /// as their keys sort in Finder, then own tasks by title, then summaries
    /// by text, then the time under none.
    internal func isListed(before other: Self) -> Bool {
        let (rank, name) = order
        let (otherRank, otherName) = other.order
        return rank == otherRank ? name.localizedStandardCompare(otherName) == .orderedAscending : rank < otherRank
    }

    private var order: (Int, String) {
        switch subject {
        case .issue: (0, issueKey)
        case let .task(task): (1, task.title)
        case let .summary(summary?, _): (2, summary)
        case .summary(nil, _): (3, "")
        }
    }
}

extension Project {
    /// The project's own task whose reference holds `number`, see
    /// ``TicketNumber/isHeld(by:)``: the open ones first, then by title.
    /// `nil` for none.
    func ownTask(referencedBy number: TicketNumber) -> OwnTask? {
        (ownTasks ?? []).filter { $0.reference.map(number.isHeld(by:)) == true }.min { task, other in
            task.state == other.state
                ? task.title.localizedStandardCompare(other.title) == .orderedAscending
                : task.state == .open
        }
    }

    /// The project's open task whose title is most like `summary`, or `nil`
    /// when no open title shares a word with it. Words are runs of 4 or more
    /// letters or digits, in any case and with or without accents. A title
    /// scores the words it shares over the words in either, and a tie goes
    /// to the first by title.
    ///
    /// ponytail: a word heuristic, so "import" and "imports" share nothing.
    /// Compare stems, or ask a language model, if suggestions miss.
    func ownTask(like summary: String) -> OwnTask? {
        func words(_ text: String) -> Set<String> {
            Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.filter { $0.count >= 4 }.map(String.init))
        }
        let wanted = words(summary)
        var best: (task: OwnTask, score: Double)?
        let open = (ownTasks ?? []).filter { $0.state == .open }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        for task in open {
            let title = words(task.title)
            let shared = wanted.intersection(title).count
            let score = Double(shared) / Double(max(1, wanted.union(title).count))
            if shared > 0, score > best?.score ?? 0 {
                best = (task, score)
            }
        }
        return best?.task
    }
}
