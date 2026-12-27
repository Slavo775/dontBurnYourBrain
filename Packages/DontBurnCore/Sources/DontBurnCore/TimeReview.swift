import Foundation
import SwiftData

/// One day's tracked time per issue, for the trackers that keep time, rounded
/// by each workspace's rule, with what he changed kept beside it.
///
/// Only a project whose time is tracked and whose tracker account keeps time
/// shows, see ``isOffered(in:keepsTime:)``, so time with no project never
/// does. Each issue key its entries name on the day is a row, and its time
/// without an issue one more. An entry naming an own task, whose key is the
/// task's identifier, is in no row, see ``IssueLink/staysInApp``. The day's
/// items come from ``DayLog``, so midnight, `now` and the breaks count as
/// the day view counts them. Stored entries are never rounded: rounding
/// happens here only, and both numbers are kept. A row whose worklog is in
/// a tracker shows even when its time is gone, so the worklog can still be
/// removed, and so does a row with agent time he accepted from a proposal,
/// which it sends with its tracked time.
public struct TimeReview {
    /// The longest comment kept, in UTF-16 code units, as Jira counts them:
    /// Jira Cloud's limit for a text field, which it does not let a site change.
    public static let commentLimit = 32767
    /// The longest time a row can send: a whole day.
    public static let maximumTime: TimeInterval = 24 * 60 * 60

    /// What tells the rows apart: the project, and the issue's key or none.
    public struct RowID: Hashable, Sendable {
        /// The project's identifier.
        public let projectID: UUID
        /// The issue's key, or `nil` for the time without an issue.
        public let issueKey: String?
    }

    /// One project's time on one issue, or on none, on the day.
    public struct Row: Identifiable {
        /// The project the time is for.
        public let project: Project
        /// The issue, as its latest entry with a title names it, or `nil` for
        /// the project's time without an issue, which is never sent.
        public let issue: Issue?
        /// The tracked time and its part in breaks, as the day view counts them.
        public let time: Tally
        /// The part of ``time`` its meeting entries hold, counted the same
        /// way, or `nil` when it holds none.
        public let meetings: TimeInterval?
        /// ``time`` rounded to the nearest step of the workspace, or to whole
        /// minutes for a tracker that takes them so, see
        /// ``TrackerKind/takesRoundedTime`` and
        /// ``TimeReview/rounded(_:toStep:)``, with ``proposed`` added.
        public let rounded: TimeInterval
        /// The agent time he accepted from a proposal, or `nil` for none. See ``SchemaV8/AcceptedProposal``.
        public let proposed: TimeInterval?
        /// His own number, or `nil` while he has not changed the rounded one.
        public let ownTime: TimeInterval?
        /// His comment for the tracker, or, while the row was never sent and
        /// he wrote none, the notes of its work and meeting entries, see
        /// ``TimeReview/prefill(from:push:)``.
        public let comment: String
        /// Whether he left the row out.
        public let isLeftOut: Bool
        /// The workspace's rounding step in minutes, at least 1.
        public let stepMinutes: Int
        /// Midnight at the start of the day.
        let day: Date
        /// The entries whose time the row holds.
        let entries: [TimeEntry]
        /// The issue keys of the project's rows that day, `nil` for its time
        /// without an issue, so a relink knows when two rows become one.
        let projectKeys: Set<String?>
        /// What was sent of the row, or `nil` when nothing was tried.
        let push: WorklogPush?
        /// The account ``push`` went to, or `nil` when it is gone or there is no push.
        let pushAccount: TrackerAccount?
        /// Where the row's time starts on the day: its first entry's start,
        /// or midnight for one that began the day before.
        let start: Date

        /// The project and the issue's key.
        public var id: RowID {
            RowID(projectID: project.id, issueKey: issue?.key)
        }

        /// What goes to the tracker: his own number, or the rounded one.
        public var toTracker: TimeInterval {
            ownTime ?? rounded
        }

        /// ``toTracker`` less the tracked time and ``proposed``.
        public var difference: TimeInterval {
            toTracker - time.tracked - (proposed ?? 0)
        }

        /// Whether the row goes to the tracker: it has an issue and is not left out.
        public var isSendable: Bool {
            issue != nil && !isLeftOut
        }

        /// ``toTracker`` moved by `steps` of the workspace's step, up for a
        /// positive number and down for a negative one, held between 0:00
        /// and ``TimeReview/maximumTime``. A number he typed off the steps
        /// keeps its minutes: 3:11 and one step of 15 give 3:26.
        public func stepped(_ steps: Int) -> TimeInterval {
            TimeReview.held(toTracker + TimeInterval(steps * stepMinutes * 60))
        }
    }

    /// One project's rows: its issues by key, then its time without one.
    public struct ProjectRows: Identifiable {
        /// The project, archived or not.
        public let project: Project
        /// Its rows.
        public let rows: [Row]

        /// The project's identifier.
        public var id: PersistentIdentifier {
            project.persistentModelID
        }
    }

    /// One workspace's projects with rows, in their order.
    public struct WorkspaceRows: Identifiable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// Its projects with rows.
        public let projects: [ProjectRows]

        /// The workspace's identifier.
        public var id: PersistentIdentifier {
            workspace.persistentModelID
        }
    }

    /// Midnight at the start of the day.
    public let day: Date
    /// The workspaces with rows: active ones in their order, then archived ones.
    public let workspaces: [WorkspaceRows]

    /// Every row, in order.
    public var rows: [Row] {
        workspaces.flatMap(\.projects).flatMap(\.rows)
    }

    /// The tracked time of every row.
    public var tracked: TimeInterval {
        rows.reduce(0) { $0 + $1.time.tracked }
    }

    /// What goes to the tracker: the sum of the rows that are sent, see ``Row/isSendable``.
    public var toSend: TimeInterval {
        rows.filter(\.isSendable).reduce(0) { $0 + $1.toTracker }
    }

    /// The review of the day that contains `date`, read from `context` as it
    /// stands at `now`. `keepsTime` tells whether an account's tracker keeps
    /// time, as its adapter's ``TrackerCapability/keepTime`` says.
    public init(
        day date: Date, in context: ModelContext, now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws {
        let log = try DayLog(day: date, in: context, now: now, calendar: calendar)
        let day = log.day
        self.day = day
        let changes = try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate { $0.day == day }))
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate { $0.day == day }))
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate { $0.day == day }))
        let accounts = pushes.isEmpty ? [] : try context.fetch(FetchDescriptor<TrackerAccount>())
        var reviewed: [PersistentIdentifier: Bool] = [:]
        var byProject: [PersistentIdentifier: ProjectItems] = [:]
        for item in log.items {
            guard let project = item.entry.project, item.entry.issueLink?.staysInApp != true else { continue }
            let id = project.persistentModelID
            let isReviewed = reviewed[id] ?? Self.isReviewed(project, keepsTime: keepsTime)
            reviewed[id] = isReviewed
            guard isReviewed else { continue }
            byProject[id, default: (project, [:])].items[item.entry.issueLink?.key, default: []].append(item)
        }
        try Self.addRows(for: pushes, accepted, to: &byProject, in: context, keepsTime: keepsTime)
        let projects = byProject.values.compactMap { project, items -> (workspace: Workspace, rows: ProjectRows)? in
            guard let workspace = project.workspace else { return nil }
            let keys = Set(items.keys)
            let rows = items
                .sorted { Self.isListed($0.key, before: $1.key) }
                .map { key, items in
                    // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
                    let push = pushes.first { $0.projectID == project.id && $0.issueKey == key }
                    return Row(
                        project: project, day: day, items: items, workspace: workspace, projectKeys: keys,
                        change: changes.first { $0.projectID == project.id && $0.issueKey == key },
                        push: push, pushAccount: push?.holder(among: accounts),
                        accepted: accepted.first { $0.projectID == project.id && $0.issueKey == key },
                    )
                }
            return (workspace, ProjectRows(project: project, rows: rows))
        }
        workspaces = Dictionary(grouping: projects) { $0.workspace.persistentModelID }.values
            .compactMap { group -> WorkspaceRows? in
                guard let workspace = group.first?.workspace else { return nil }
                let projects = group.map(\.rows).sorted { $0.project.isListed(before: $1.project) }
                return WorkspaceRows(workspace: workspace, projects: projects)
            }
            .sorted { $0.workspace.isListed(before: $1.workspace) }
    }

    /// Whether the window offers the review: some project's time is tracked
    /// and its tracker account keeps time, as `keepsTime` says.
    public static func isOffered(in context: ModelContext, keepsTime: (TrackerAccount) -> Bool) throws -> Bool {
        try context.fetch(FetchDescriptor<Project>()).contains { isReviewed($0, keepsTime: keepsTime) }
    }

    /// `time` rounded to the nearest multiple of `step` minutes, a tie
    /// upward, from its whole minutes. A step of 0 or less rounds nothing.
    /// With 15, 3:11 gives 3:15, 1:49 gives 1:45 and 0:07 gives 0:00.
    public static func rounded(_ time: TimeInterval, toStep step: Int) -> TimeInterval {
        let step = max(1, step)
        let minutes = Int((max(0, time) / 60).rounded(.down))
        return TimeInterval((minutes + step / 2) / step * step * 60)
    }

    /// The day after `day`, or `nil` when it is later than the day of `now`.
    /// The review never goes past today.
    public static func day(after day: Date, now: Date, calendar: Calendar) -> Date? {
        let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
        return next <= calendar.startOfDay(for: now) ? next : nil
    }

    /// Whether `project`'s rows show: its time is tracked, and its tracker
    /// account keeps time, as `keepsTime` says.
    static func isReviewed(_ project: Project, keepsTime: (TrackerAccount) -> Bool) -> Bool {
        project.isTimeTracked && project.trackerAccount.map(keepsTime) == true
    }

    /// Whether the row of `key` lists before the row of `other`: issues in the
    /// order keys sort in Finder, then the time without an issue.
    private static func isListed(_ key: String?, before other: String?) -> Bool {
        guard let key else { return false }
        guard let other else { return true }
        return key.localizedStandardCompare(other) == .orderedAscending
    }
}

extension TimeReview.Row {
    /// The row of `items`, the day's parts of the project's entries on one
    /// issue or on none, with `change` applied and `workspace`'s step, and
    /// `push`, which went to `pushAccount`, and the time he `accepted`.
    ///
    /// With no items and nothing accepted, the row of a worklog whose time is
    /// gone, it goes with what was sent until he changes it, so nothing
    /// changes in the tracker by itself. A row with no comment of his offers
    /// its entries' notes, see ``TimeReview/prefill(from:push:)``, until its push
    /// holds a worklog, or may, so nothing sent turns changed when a note
    /// changes. A push that only keeps why a try failed holds none. Sending
    /// keeps what it sent as his comment.
    init(
        project: Project, day: Date, items: [DayLog.Item], workspace: Workspace, projectKeys: Set<String?>,
        change: ReviewChange?, push: WorklogPush?, pushAccount: TrackerAccount?, accepted: AcceptedProposal? = nil,
    ) {
        var time = Tally(), meetings = Tally()
        for item in items {
            time.add(item)
            if item.entry.kind == .meeting {
                meetings.add(item)
            }
        }
        self.meetings = meetings.tracked > 0 ? meetings.tracked : nil
        let links = items.compactMap(\.entry.issueLink)
        self.project = project
        // As History's issue totals: the latest title that is not empty.
        let key = push?.issueKey ?? accepted?.issueKey
        issue = (links.last { !$0.title.isEmpty } ?? links.last)?.issue ?? key.map {
            Issue(trackerKind: pushAccount?.kind ?? project.trackerAccount?.kind, key: $0, title: "")
        }
        self.time = time
        stepMinutes = max(1, workspace.roundingStepMinutes)
        // By the tracker that holds the row, so what was sent stays as it is when the project changes its own.
        let step = (pushAccount ?? project.trackerAccount)?.kind.takesRoundedTime == false ? 1 : stepMinutes
        proposed = accepted.map { TimeInterval($0.minutes * 60) }
        rounded = items.isEmpty && proposed == nil
            ? TimeInterval(push?.sentSeconds ?? 0)
            : min(TimeReview.rounded(time.tracked, toStep: step) + (proposed ?? 0), TimeReview.maximumTime)
        ownTime = change?.minutes.map { TimeInterval($0 * 60) }
        let own = change?.comment ?? ""
        comment = own.isEmpty ? TimeReview.prefill(from: items.map(\.entry), push: push) : own
        isLeftOut = change?.isLeftOut ?? false
        self.day = day
        entries = items.map(\.entry)
        self.projectKeys = projectKeys
        self.push = push
        self.pushAccount = pushAccount
        start = items.map(\.start).min() ?? push?.sentStart ?? accepted?.start ?? day
    }
}

public extension TimeReview.Row {
    /// Keeps `time` as his own number for the tracker, in whole minutes from
    /// 0:00 to ``TimeReview/maximumTime``, and saves it.
    func keep(_ time: TimeInterval, in context: ModelContext) throws {
        try change(in: context) { $0.minutes = Int(TimeReview.held(time) / 60) }
    }

    /// Keeps `comment` as his comment for the tracker, as
    /// ``TimeReview/comment(typed:over:limit:)`` says over the notes the row
    /// offers, and saves it.
    func keep(comment: String, in context: ModelContext) throws {
        let own = TimeReview.comment(
            typed: comment, over: TimeReview.prefill(from: entries, push: push),
            limit: trackerKind?.commentLimit ?? TimeReview.commentLimit,
        )
        try change(in: context) { $0.comment = own }
    }

    /// Keeps whether he left the row out, and saves it.
    func keep(isLeftOut: Bool, in context: ModelContext) throws {
        try change(in: context) { $0.isLeftOut = isLeftOut }
    }

    /// Links the row's entries to `issue`, or to none with `nil`, as the
    /// entry sheet links an entry's issue, and carries his changes along. The
    /// same key as the row's changes nothing.
    ///
    /// Nothing changes for a row whose time is in the tracker, see
    /// ``TimeReviewError/inTracker``. A failed send of the row is forgotten,
    /// since it named the issue before.
    ///
    /// Every entry is checked first, and nothing changes when one is refused:
    /// with ``EntryChangeError/runningBlock`` when it runs or its block runs,
    /// as ``EntryEditor/update(_:to:at:)`` refuses, or with an
    /// ``IssueLinkError`` when its project cannot link `issue`. An entry that
    /// crosses midnight is stored once, so it takes the issue on both days.
    ///
    /// When the project has no row on `issue` that day, his changes move with
    /// the row. When it has one, the two rows are one from then on, and the
    /// merged row starts fresh, as the owner asked: both rows lose his number
    /// and his left-out choice, so it goes with the rounded time and is sent.
    /// Both comments stay, the other row's first, then "; " and the moved
    /// row's, cut to ``TimeReview/commentLimit``. Accepted agent time moves
    /// too, see ``moveAccepted(to:in:)``.
    func relink(to issue: Issue?, in context: ModelContext, at now: Date) throws {
        guard issue?.key != self.issue?.key else { return }
        if let push, push.worklogID != nil || push.isOutcomeUnknown {
            throw TimeReviewError.inTracker
        }
        try TimerEngine(context: context).settle(at: now)
        for entry in entries {
            guard !EntryEditor.isNoteOnly(entry) else { throw EntryChangeError.runningBlock }
            try issue?.checkLinkable(for: entry.project)
        }
        for entry in entries {
            try entry.link(fitting: issue)
        }
        let own = try stored(id, in: context)
        let other = try stored(TimeReview.RowID(projectID: project.id, issueKey: issue?.key), in: context)
        let merges = projectKeys.contains(issue?.key)
        let comments = [other?.comment, own?.comment].compactMap(\.self).filter { !$0.isEmpty }
        // With no row on `issue` that day, a change kept for it belongs to no
        // row, so it goes, and the moved row's changes take its place.
        if let other {
            context.delete(other)
        }
        if merges {
            if let own {
                context.delete(own)
            }
            if !comments.isEmpty {
                let merged = ReviewChange(day: day, projectID: project.id, issueKey: issue?.key)
                merged.comment = TimeReview.capped(comments.joined(separator: "; "))
                context.insert(merged)
            }
        } else {
            own?.issueKey = issue?.key
        }
        try moveAccepted(to: issue?.key, in: context)
        if let push {
            context.delete(push)
        }
        try context.save()
    }

    /// Applies `edit` to the row's stored change, made first when it has
    /// none, and saves it.
    private func change(in context: ModelContext, _ edit: (ReviewChange) -> Void) throws {
        let change = try stored(id, in: context) ?? {
            let change = ReviewChange(day: day, projectID: project.id, issueKey: issue?.key)
            context.insert(change)
            return change
        }()
        edit(change)
        try context.save()
    }

    /// The stored change of the row `id` on the row's day, or `nil` for none.
    private func stored(_ id: TimeReview.RowID, in context: ModelContext) throws -> ReviewChange? {
        let (day, projectID, key) = (day, id.projectID, id.issueKey)
        // ponytail: the first of several. Only sync can make a second one;
        // merge them when it arrives.
        return try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first
    }
}
