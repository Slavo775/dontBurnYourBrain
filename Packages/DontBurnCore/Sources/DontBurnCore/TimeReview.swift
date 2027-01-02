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
        /// The agent time he accepted from a proposal, or `nil` for none. See ``SchemaV17/AcceptedProposal``.
        public let proposed: TimeInterval?
        /// His own number, or `nil` while he has not changed the rounded one.
        public let ownTime: TimeInterval?
        /// His comment for the tracker, or, while the row was never sent and
        /// he wrote none, the notes of its work and meeting entries, see
        /// ``TimeReview/prefill(from:push:)``.
        public let comment: String
        /// Whether he left the row out.
        public let isLeftOut: Bool
        /// Whether the app itself brings the row to its tracker, without his
        /// click, see ``TimeReview/goesByItself(_:on:since:)``.
        public let goesByItself: Bool
        /// Whether the row's day is one the app looks at without a change of
        /// it, see ``TimeReview/isLookedAt(_:now:calendar:)``.
        let isLookedAt: Bool
        /// The workspace's rounding step in minutes, at least 1.
        public let stepMinutes: Int
        /// Midnight at the start of the day.
        let day: Date
        /// The entries whose time the row holds.
        let entries: [TimeEntry]
        /// The issue keys of the project's rows that day, `nil` for its time
        /// without an issue, so a relink knows when two rows become one.
        let projectKeys: Set<String?>
        /// What was sent of the row, or of his part of it, and of the agents', see ``Part``.
        let sent: Sent, sentAgents: Sent
        /// Where the row's time starts on the day: its first entry's start,
        /// or midnight for one that began the day before.
        let start: Date
        /// When the agent began that day.
        let agentStart: Date
        /// The account that the time he accepted is for, see
        /// ``SchemaV17/AcceptedProposal/trackerAccountID``.
        let acceptedAccountID: UUID?
        /// Whether he wrote no comment of his own, so ``comment`` is what the notes offer.
        let isCommentOffered: Bool
        /// How another app that sends the project's time to its tracker
        /// stands to it that day, or `nil` for none. See ``forward``.
        let forwarding: TimeForward?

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

        /// Whether the row goes to the tracker from here: it has an issue, is
        /// not left out, and no other app sends it.
        public var isSendable: Bool {
            issue != nil && !isLeftOut && forward == nil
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

    /// The rows with an entry that still runs, which the review leaves out
    /// when it was asked to.
    let running: Set<RowID>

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
    /// time, as its adapter's ``TrackerCapability/keepTime`` says, and
    /// `writesSince` the first day whose time the app brings to a tracker by
    /// itself, or `nil` while it never does, see ``Row/goesByItself``. With
    /// `isFinished` it counts only entries that ended, for what is written
    /// before he sees it. `forward` tells how another app that sends a
    /// project's time to its tracker stands to the day, see ``TimeForwarding``.
    public init(
        day date: Date, in context: ModelContext, now: Date, calendar: Calendar, writesSince: Date? = nil,
        isFinished: Bool = false, keepsTime: (TrackerAccount) -> Bool,
        forward: (Project, Date) throws -> TimeForward? = { _, _ in nil },
    ) throws {
        let log = try DayLog(day: date, in: context, now: now, calendar: calendar)
        let day = log.day
        self.day = day
        let changes = try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate { $0.day == day }))
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate { $0.day == day }))
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate { $0.day == day }))
        let accounts = pushes.isEmpty ? [] : try context.fetch(FetchDescriptor<TrackerAccount>())
        var (byProject, running) = Self.reviewed(log.items, isFinished: isFinished, keepsTime: keepsTime)
        self.running = running
        try Self.addRows(for: pushes, accepted, to: &byProject, in: context, keepsTime: keepsTime)
        let writesSince = try writesSince.flatMap { since in
            try Self.isKeptAtOtherMidnight(day, in: context, calendar: calendar) ? nil : since
        }
        let isLookedAt = Self.isLookedAt(day, now: now, calendar: calendar)
        let projects = try byProject.values.compactMap { project, items -> (workspace: Workspace, rows: ProjectRows)? in
            guard let workspace = project.workspace else { return nil }
            let (keys, forwarding) = try (Set(items.keys), forward(project, day))
            let rows = items
                .sorted { Self.isListed($0.key, before: $1.key) }
                .map { key, items in
                    // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
                    let ofRow = pushes.filter { $0.projectID == project.id && $0.issueKey == key }
                    let sent = Sent(ofRow.first { !$0.isAgents }, among: accounts)
                    let sentAgents = Sent(ofRow.first(where: \.isAgents), among: accounts)
                    return Row(
                        project: project, day: day, items: items, workspace: workspace, projectKeys: keys,
                        change: changes.first { $0.projectID == project.id && $0.issueKey == key },
                        sent: sent, sentAgents: sentAgents,
                        accepted: accepted.shown(for: key, of: project, in: sent.account ?? sentAgents.account),
                        writesSince: writesSince, isLookedAt: isLookedAt, forwarding: forwarding,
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

    /// The day's `items` that the review shows, by project and issue key,
    /// and, with `isFinished`, the rows of those it leaves out because their
    /// entry still runs.
    private static func reviewed(
        _ items: [DayLog.Item], isFinished: Bool, keepsTime: (TrackerAccount) -> Bool,
    ) -> (byProject: [PersistentIdentifier: ProjectItems], running: Set<RowID>) {
        var reviewed: [PersistentIdentifier: Bool] = [:]
        var byProject: [PersistentIdentifier: ProjectItems] = [:]
        var running: Set<RowID> = []
        for item in items {
            guard let project = item.entry.project, item.entry.issueLink?.staysInApp != true else { continue }
            let id = project.persistentModelID
            let isReviewed = reviewed[id] ?? isReviewed(project, keepsTime: keepsTime)
            reviewed[id] = isReviewed
            guard isReviewed else { continue }
            let key = item.entry.issueLink?.key
            if isFinished, item.entry.end == nil {
                running.insert(RowID(projectID: project.id, issueKey: key))
            } else {
                byProject[id, default: (project, [:])].items[key, default: []].append(item)
            }
        }
        return (byProject, running)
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
    /// what was `sent` of it and of the agents' part, and the time he `accepted`.
    ///
    /// With no items and nothing accepted, the row of a worklog whose time is
    /// gone, it goes with what was sent until he changes it, so nothing
    /// changes in the tracker by itself. A row that goes by itself, from
    /// `writesSince` on, has 0:00 then, whatever number he typed for the time
    /// that is gone, so its worklog goes too. A row with
    /// no comment of his offers its entries' notes, see
    /// ``TimeReview/prefill(from:push:goesByItself:)``, until its push
    /// holds a worklog, or may, so nothing sent turns changed when a note
    /// changes. A push that only keeps why a try failed holds none. Sending
    /// keeps what it sent as his comment.
    init(
        project: Project, day: Date, items: [DayLog.Item], workspace: Workspace, projectKeys: Set<String?>,
        change: ReviewChange?, sent: TimeReview.Sent = .init(), sentAgents: TimeReview.Sent = .init(),
        accepted: AcceptedProposal? = nil, writesSince: Date? = nil, isLookedAt: Bool = true,
        forwarding: TimeForward? = nil,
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
        // The tracker that holds the row, so what was sent stays as it is when the project takes another one.
        let kind = (sent.account ?? sentAgents.account ?? project.trackerAccount)?.kind
        // As History's issue totals: the latest title that is not empty.
        let key = sent.push?.issueKey ?? sentAgents.push?.issueKey ?? accepted?.issueKey
        issue = (links.last { !$0.title.isEmpty } ?? links.last)?.issue
            ?? key.map { Issue(trackerKind: kind, key: $0, title: "") }
        self.time = time
        let (isGone, isHis) = (items.isEmpty && accepted == nil, !items.isEmpty || sent.mayHoldWorklog)
        let isTheirs = accepted != nil || sentAgents.mayHoldWorklog
        goesByItself = TimeReview.goesByItself(
            (isHis ? [sent] : []) + (isTheirs ? [sentAgents] : []), of: project, on: day, since: writesSince,
        )
        self.isLookedAt = isLookedAt
        self.forwarding = forwarding
        stepMinutes = max(1, workspace.roundingStepMinutes)
        let step = kind?.takesRoundedTime == false ? 1 : stepMinutes
        proposed = accepted.map { TimeInterval($0.minutes * 60) }
        rounded = isGone && !goesByItself
            ? TimeInterval(sent.seconds + sentAgents.seconds)
            : min(TimeReview.rounded(time.tracked, toStep: step) + (proposed ?? 0), TimeReview.maximumTime)
        ownTime = isGone && goesByItself ? nil : change?.minutes.map { TimeInterval($0 * 60) }
        let own = change?.comment ?? ""
        isCommentOffered = own.isEmpty
        comment = own.isEmpty
            ? TimeReview.prefill(from: items.map(\.entry), push: sent.push, goesByItself: goesByItself) : own
        isLeftOut = change?.isLeftOut ?? false
        self.day = day
        entries = items.map(\.entry)
        self.projectKeys = projectKeys
        self.sent = sent
        self.sentAgents = sentAgents
        start = items.map(\.start).min() ?? sent.push?.sentStart ?? accepted?.start ?? day
        agentStart = accepted?.start ?? sentAgents.push?.sentStart ?? day
        acceptedAccountID = accepted?.trackerAccountID
    }
}
