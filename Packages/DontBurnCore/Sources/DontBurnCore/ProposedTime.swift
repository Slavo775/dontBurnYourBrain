import Foundation
import SwiftData

/// What the agents worked on in the last ``AgentTimeLog/keepingDays`` days,
/// offered for logging: one proposal per project, issue and day, and, for
/// the time without an issue, per project, summary and day.
///
/// A proposal holds the agent time, summed over every session's stretches
/// that day, so two sessions on one issue at once count twice, and his own
/// time on top, one value for every workspace. Its total is rounded by the
/// workspace's step, as the time review rounds. A block's tracked time on
/// the issue that day shows beside it and is never subtracted. Time on an
/// issue is proposed only for a project whose time is tracked and whose
/// tracker account keeps time, as in the time review. Time without an issue
/// is proposed for a project that keeps it, see
/// ``SchemaV16/Project/keepsAgentTimeWithoutIssue(keepsTime:)``: on the
/// issue or the own task a ticket number in it names, or else under its
/// summary, see ``place(of:in:keepsTime:)``. A proposal he accepted or
/// dismissed does not come back, and nothing is logged until he sends it
/// from the time review.
public struct ProposedTime {
    /// His own time per proposal and day, in minutes, before he changes it.
    public static let defaultOwnMinutes = 15
    /// The own times the app accepts, in minutes.
    public static let ownMinutesRange = 0 ... 120

    /// One project's agent time on one issue, own task or summary on one day.
    public struct Proposal: Identifiable {
        /// The day, project and issue, own task or summary.
        public let id: ProposalID
        /// The project.
        public let project: Project
        /// What the time is on.
        public let subject: Subject
        /// The issue's title as the agent's session last had it, or `nil` for
        /// none, as for an own task or a summary.
        public let issueTitle: String?
        /// The agent time, in whole minutes.
        public let agentTime: TimeInterval
        /// His own time on top.
        public let ownTime: TimeInterval
        /// ``agentTime`` and ``ownTime`` rounded to the workspace's step, at
        /// most ``TimeReview/maximumTime``. What accepting puts into the time review.
        public let total: TimeInterval
        /// The time blocks tracked on the issue in the project that day, as
        /// the time review counts it, or 0 when none did.
        public let blockTime: TimeInterval
        /// Whether a stretch of it was cut, so the agent may have stopped earlier.
        public let isCut: Bool
        /// When the agent began working on the issue that day.
        public let start: Date
        /// Where Accept may put time under a summary, in order, see
        /// ``choices(summary:number:in:keepsTime:)``. Empty for an issue or
        /// an own task, which Accept puts the time on at once.
        public let choices: [AcceptChoice]
        /// The day's part of each stretch it holds, which closing it marks
        /// as handled, see ``AgentTimeLog/close(_:)``.
        public let stretchDays: Set<StretchDay>

        /// Midnight at the start of the day.
        public var day: Date {
            id.day
        }

        /// The issue's key, the own task's identifier, or, under a summary,
        /// ``ProposalID/summaryPrefix`` and the compared summary.
        public var issueKey: String {
            id.issueKey
        }
    }

    /// One project's proposals on one day, by issue key.
    public struct ProjectProposals: Identifiable {
        /// The project's workspace.
        public let workspace: Workspace
        /// The project.
        public let project: Project
        /// Its proposals.
        public let proposals: [Proposal]

        /// The project's identifier.
        public var id: PersistentIdentifier {
            project.persistentModelID
        }
    }

    /// One day's proposals: active workspaces in their order, then archived
    /// ones, and their projects in their order.
    public struct Day: Identifiable {
        /// Midnight at the start of the day.
        public let day: Date
        /// The projects with proposals.
        public let projects: [ProjectProposals]

        /// The day.
        public var id: Date {
            day
        }
    }

    /// The days with proposals, newest first.
    public let days: [Day]

    /// Every proposal, in order.
    public var proposals: [Proposal] {
        days.flatMap(\.projects).flatMap(\.proposals)
    }

    /// The open proposals of `log` at `now`, with `ownMinutes` of his own
    /// time each, read from `context`. `keepsTime` tells whether an
    /// account's tracker keeps time, as its adapter's
    /// ``TrackerCapability/keepTime`` says.
    ///
    /// Each stretch's time counts on the days it lies in, in `calendar`. A
    /// stretch with no event for ``AgentTimeLog/silenceLimit`` counts up to
    /// its last event and reads as cut. A stretch's part of a day he handled
    /// in a proposal he closed is left out, wherever it would go now, and so
    /// is a proposal whose total rounds to 0:00, or he closed.
    public init(
        log: AgentTimeLog, ownMinutes: Int, in context: ModelContext, now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws {
        let projects = try Dictionary(
            context.fetch(FetchDescriptor<Project>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first },
        )
        let parts = Self.parts(of: log, in: projects, now: now, calendar: calendar, keepsTime: keepsTime)
        let own = TimeInterval(ownMinutes * 60)
        var blockTimes: [Date: [TimeReview.RowID: TimeInterval]] = [:]
        var found: [Proposal] = []
        for (id, part) in parts where !log.closed.contains(id) {
            guard let project = projects[id.projectID], let workspace = project.workspace else { continue }
            let agent = (part.seconds / 60).rounded(.down) * 60
            let step = max(1, workspace.roundingStepMinutes)
            let total = min(TimeReview.rounded(agent + own, toStep: step), TimeReview.maximumTime)
            guard total >= 60 else { continue }
            if blockTimes[id.day] == nil {
                blockTimes[id.day] = try Self.blockTimes(on: id.day, in: context, now: now, calendar: calendar)
            }
            let choices = if case let .summary(summary, number) = part.subject {
                Self.choices(summary: summary, number: number, in: project, keepsTime: keepsTime)
            } else {
                [AcceptChoice]()
            }
            found.append(Proposal(
                id: id, project: project, subject: part.subject, issueTitle: part.title, agentTime: agent,
                ownTime: own, total: total,
                blockTime: blockTimes[id.day]?[TimeReview.RowID(projectID: project.id, issueKey: id.issueKey)] ?? 0,
                isCut: part.isCut, start: part.start, choices: choices, stretchDays: part.stretchDays,
            ))
        }
        days = Self.grouped(found)
    }

    /// Whether the window offers the proposals at `now`, while he wants
    /// them: `log` holds a stretch, which only the hook brings, that could be
    /// proposed. It lies in the last ``AgentTimeLog/keepingDays`` days, in
    /// `calendar`, and has an issue in a project whose time is tracked and
    /// whose tracker keeps time, or none in a project that keeps such time,
    /// see ``SchemaV16/Project/keepsAgentTimeWithoutIssue(keepsTime:)``.
    /// Agent time that only grew old, or lies in other projects, offers
    /// nothing. Closed proposals and handled stretches still count, so the
    /// page stays, with "Nothing proposed", after the last one is closed.
    public static func isOffered(
        log: AgentTimeLog, in context: ModelContext, now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws -> Bool {
        guard !log.stretches.isEmpty else { return false }
        let projects = try context.fetch(FetchDescriptor<Project>())
        let reviewed = Set(projects.filter { TimeReview.isReviewed($0, keepsTime: keepsTime) }.map(\.id))
        let keeping = Set(projects.filter { $0.keepsAgentTimeWithoutIssue(keepsTime: keepsTime) }.map(\.id))
        return log.stretches.contains { stretch in
            (stretch.issueKey == nil ? keeping : reviewed).contains(stretch.projectID)
                && !days(of: stretch, at: now, calendar: calendar, leaving: []).isEmpty
        }
    }

    /// What the stretches of `log` add up to at `now`, per proposal, in the
    /// `projects` that propose them, by their identifiers.
    private static func parts(
        of log: AgentTimeLog, in projects: [UUID: Project], now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) -> [ProposalID: Part] {
        var proposes: [UUID: (issues: Bool, summaries: Bool)] = [:]
        var parts: [ProposalID: Part] = [:]
        for stretch in log.stretches {
            guard let project = projects[stretch.projectID] else { continue }
            let proposed = proposes[project.id] ?? (
                TimeReview.isReviewed(project, keepsTime: keepsTime),
                project.keepsAgentTimeWithoutIssue(keepsTime: keepsTime),
            )
            proposes[project.id] = proposed
            guard stretch.issueKey == nil ? proposed.summaries : proposed.issues else { continue }
            let place = place(of: stretch, in: project, keepsTime: keepsTime)
            let isCut = stretch.isCut
                || (stretch.isOpen && now.timeIntervalSince(stretch.end) >= AgentTimeLog.silenceLimit)
            for (day, next) in days(of: stretch, at: now, calendar: calendar, leaving: log.handled) {
                let start = max(stretch.start, day)
                let id = ProposalID(day: day, projectID: project.id, issueKey: place.key)
                let length = max(0, min(stretch.end, next).timeIntervalSince(start))
                parts[id, default: Part(start: start, subject: place.subject)]
                    .add(length, at: start, stretch: stretch, subject: place.subject, isCut: isCut)
                parts[id]?.stretchDays.insert(StretchDay(sessionID: stretch.sessionID, start: stretch.start, day: day))
            }
        }
        return parts
    }

    /// Midnight at the start of the oldest day proposed at `now`.
    static func oldestDay(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1 - AgentTimeLog.keepingDays, to: today) ?? today
    }

    /// His own time, in minutes, read back from outside: `minutes` when it is
    /// in ``ownMinutesRange``, otherwise ``defaultOwnMinutes``.
    public static func ownMinutes(remembered minutes: Int?) -> Int {
        minutes.flatMap { ownMinutesRange.contains($0) ? $0 : nil } ?? defaultOwnMinutes
    }

    /// The time each project tracked on each issue on `day`, as the time
    /// review counts it.
    private static func blockTimes(
        on day: Date, in context: ModelContext, now: Date, calendar: Calendar,
    ) throws -> [TimeReview.RowID: TimeInterval] {
        var tallies: [TimeReview.RowID: Tally] = [:]
        for item in try DayLog(day: day, in: context, now: now, calendar: calendar).items {
            guard let project = item.entry.project, let key = item.entry.issueLink?.key else { continue }
            tallies[TimeReview.RowID(projectID: project.id, issueKey: key), default: Tally()].add(item)
        }
        return tallies.mapValues(\.tracked)
    }

    /// `proposals` by day, newest first, then by workspace and project in
    /// their order, then as ``Proposal/isListed(before:)`` says.
    private static func grouped(_ proposals: [Proposal]) -> [Day] {
        Dictionary(grouping: proposals, by: \.day)
            .map { day, proposals in
                let projects = Dictionary(grouping: proposals) { $0.project.persistentModelID }.values
                    .compactMap { proposals -> ProjectProposals? in
                        guard let project = proposals.first?.project, let workspace = project.workspace else {
                            return nil
                        }
                        let sorted = proposals.sorted { $0.isListed(before: $1) }
                        return ProjectProposals(workspace: workspace, project: project, proposals: sorted)
                    }
                    .sorted {
                        $0.workspace === $1.workspace
                            ? $0.project.isListed(before: $1.project)
                            : $0.workspace.isListed(before: $1.workspace)
                    }
                return Day(day: day, projects: projects)
            }
            .sorted { $0.day > $1.day }
    }

    /// What the stretches of one proposal add up to.
    private struct Part {
        var seconds: TimeInterval = 0
        var title: String?
        var isCut = false
        /// The earliest start of its stretches that day.
        var start: Date
        /// What the time is on. Under a summary, as the latest stretch
        /// writes it, with the latest number found.
        var subject: Subject
        /// The day's part of each stretch it holds.
        var stretchDays: Set<StretchDay> = []
        /// When the title was taken, so the latest stretch's wins.
        private var titleAt = Date.distantPast
        /// When the summary was taken, so the latest stretch's wins.
        private var subjectAt = Date.distantPast

        init(start: Date, subject: Subject) {
            self.start = start
            self.subject = subject
        }

        mutating func add(_ length: TimeInterval, at start: Date, stretch: WorkStretch, subject: Subject, isCut: Bool) {
            seconds += length
            self.start = min(self.start, start)
            self.isCut = self.isCut || isCut
            if let title = stretch.issueTitle, stretch.start >= titleAt {
                self.title = title
                titleAt = stretch.start
            }
            guard case let .summary(summary, number) = subject, stretch.start >= subjectAt,
                  case let .summary(_, earlier) = self.subject
            else { return }
            self.subject = .summary(summary, number: number ?? earlier)
            subjectAt = stretch.start
        }
    }
}

public extension ProposedTime.Proposal {
    /// Puts the proposal's ``total`` onto its issue or own task, see
    /// ``accept(onto:in:)``. Throws ``ProposalError/noPlaceChosen`` under a
    /// summary, and stores nothing then.
    func accept(in context: ModelContext) throws {
        try accept(onto: id.issueKey, in: context)
    }

    /// Puts the proposal's ``total`` onto `key`, an issue of the project's
    /// tracker or an own task's identifier, and saves it. Nothing is sent.
    /// Throws ``ProposalError/noPlaceChosen`` for a summary's key, and stores
    /// nothing then.
    ///
    /// On an issue it goes into its day's time review, as proposed time on
    /// the project's row of the issue. The row starts fresh, as a merged one
    /// does: his own number and his left-out choice go, so the row sends
    /// what it tracked and what he accepted. His comment stays. On an own
    /// task it stays in the app, and the time review never shows it. Time
    /// accepted for the issue or task that day already, such as another
    /// issue's that a relink moved there, stays: the total is added to it,
    /// from the earlier start, at most a day, as a merged row keeps the sum
    /// of its tracked time.
    func accept(onto key: String, in context: ModelContext) throws {
        guard !key.hasPrefix(ProposalID.summaryPrefix) else { throw ProposalError.noPlaceChosen }
        let (day, projectID) = (id.day, id.projectID)
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        if let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first {
            accepted.minutes = min(accepted.minutes + Int(total / 60), Int(TimeReview.maximumTime / 60))
            accepted.start = min(accepted.start, start)
        } else {
            let accepted = AcceptedProposal(day: day, projectID: projectID, issueKey: key)
            accepted.minutes = Int(total / 60)
            accepted.start = start
            context.insert(accepted)
        }
        let rowKey: String? = key
        for change in try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == rowKey
        })) {
            change.minutes = nil
            change.isLeftOut = false
        }
        try context.save()
    }
}

public extension TimeReview.Row {
    /// Takes the time he accepted from a proposal off the row, and saves it.
    /// The proposal does not come back. Nothing happens when there is none.
    ///
    /// A row in its tracker with no tracked time would go back to what was
    /// sent, so nothing would change there. It keeps 0:00 as his number
    /// instead, as a sent row whose time is deleted does, so the next send
    /// removes the worklog.
    func clearProposed(in context: ModelContext) throws {
        guard let key = issue?.key, let accepted = try accepted(key, in: context) else { return }
        context.delete(accepted)
        if entries.isEmpty, let push, push.worklogID != nil || push.isOutcomeUnknown {
            try keep(0, in: context)
        }
        try context.save()
    }
}

extension TimeReview.Row {
    /// Moves the time he accepted for the row's issue to `key`, as a relink
    /// does. Onto what was accepted for that issue already, it is added, from
    /// the earlier start. Taken off to no issue, it stays on the row's issue.
    func moveAccepted(to key: String?, in context: ModelContext) throws {
        guard let key, let from = issue?.key, let own = try accepted(from, in: context) else { return }
        guard let other = try accepted(key, in: context) else {
            own.issueKey = key
            return
        }
        other.minutes = min(other.minutes + own.minutes, Int(TimeReview.maximumTime / 60))
        other.start = min(other.start, own.start)
        context.delete(own)
    }

    /// What was accepted for the project's row on `key` on the row's day, or `nil` for none.
    func accepted(_ key: String, in context: ModelContext) throws -> AcceptedProposal? {
        let (day, projectID) = (day, project.id)
        // ponytail: the first of several. Only sync can make a second one;
        // merge them when it arrives.
        return try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first
    }
}
