import Foundation
import SwiftData

/// What the agents worked on in the last ``AgentTimeLog/keepingDays`` days,
/// offered for logging: one proposal per project, issue and day.
///
/// A proposal holds the agent time, summed over every session's stretches
/// that day, so two sessions on one issue at once count twice, and his own
/// time on top, one value for every workspace. Its total is rounded by the
/// workspace's step, as the time review rounds. A block's tracked time on
/// the issue that day shows beside it and is never subtracted. Only a
/// project whose time is tracked and whose tracker account keeps time is
/// proposed, as in the time review. A proposal he accepted or dismissed does
/// not come back, and nothing is logged until he sends it from the time review.
public struct ProposedTime {
    /// His own time per issue and day, in minutes, before he changes it.
    public static let defaultOwnMinutes = 15
    /// The own times the app accepts, in minutes.
    public static let ownMinutesRange = 0 ... 120

    /// One project's agent time on one issue on one day.
    public struct Proposal: Identifiable {
        /// The day, project and issue.
        public let id: ProposalID
        /// The project.
        public let project: Project
        /// The issue's title as the agent's session last had it, or `nil` for none.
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

        /// Midnight at the start of the day.
        public var day: Date {
            id.day
        }

        /// The issue's key.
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
    /// its last event and reads as cut. A stretch without an issue is left
    /// out, and so is a proposal whose total rounds to 0:00, or he closed.
    public init(
        log: AgentTimeLog, ownMinutes: Int, in context: ModelContext, now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws {
        let today = calendar.startOfDay(for: now)
        let oldest = Self.oldestDay(now: now, calendar: calendar)
        let projects = try Dictionary(
            context.fetch(FetchDescriptor<Project>()).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first },
        )
        var reviewed: [UUID: Bool] = [:]
        var parts: [ProposalID: Part] = [:]
        for stretch in log.stretches {
            guard let issueKey = stretch.issueKey, let project = projects[stretch.projectID] else { continue }
            let isReviewed = reviewed[project.id] ?? TimeReview.isReviewed(project, keepsTime: keepsTime)
            reviewed[project.id] = isReviewed
            guard isReviewed else { continue }
            let isCut = stretch.isCut
                || (stretch.isOpen && now.timeIntervalSince(stretch.end) >= AgentTimeLog.silenceLimit)
            // Every day the stretch lies in, and the day it began even with no
            // time, as a cut one may have.
            var day = calendar.startOfDay(for: stretch.start)
            while day <= today, day <= stretch.start || day < stretch.end {
                let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
                let start = max(stretch.start, day)
                if day >= oldest {
                    let id = ProposalID(day: day, projectID: project.id, issueKey: issueKey)
                    let length = max(0, min(stretch.end, next).timeIntervalSince(start))
                    parts[id, default: Part(start: start)].add(length, at: start, stretch: stretch, isCut: isCut)
                }
                day = next
            }
        }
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
            found.append(Proposal(
                id: id, project: project, issueTitle: part.title, agentTime: agent, ownTime: own, total: total,
                blockTime: blockTimes[id.day]?[TimeReview.RowID(projectID: project.id, issueKey: id.issueKey)] ?? 0,
                isCut: part.isCut, start: part.start,
            ))
        }
        days = Self.grouped(found)
    }

    /// Whether the window offers the proposals at `now`, while he wants
    /// them: `log` holds a stretch, which only the hook brings, that could be
    /// proposed. It has an issue, and lies in the last ``AgentTimeLog/keepingDays`` days, in
    /// `calendar`, in a project whose time is tracked and whose tracker keeps
    /// time, so the time review is offered too. Agent time that only grew
    /// old, or lies in projects that are not reviewed, offers nothing.
    public static func isOffered(
        log: AgentTimeLog, in context: ModelContext, now: Date, calendar: Calendar,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws -> Bool {
        guard !log.stretches.isEmpty else { return false }
        let oldest = oldestDay(now: now, calendar: calendar)
        let reviewed = try Set(context.fetch(FetchDescriptor<Project>()).filter {
            TimeReview.isReviewed($0, keepsTime: keepsTime)
        }.map(\.id))
        // As the proposals count days: the one a stretch began on, and each it has time in.
        return log.stretches.contains {
            $0.issueKey != nil && ($0.start >= oldest || $0.end > oldest) && reviewed.contains($0.projectID)
        }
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
    /// their order, then by issue key as keys sort in Finder.
    private static func grouped(_ proposals: [Proposal]) -> [Day] {
        Dictionary(grouping: proposals, by: \.day)
            .map { day, proposals in
                let projects = Dictionary(grouping: proposals) { $0.project.persistentModelID }.values
                    .compactMap { proposals -> ProjectProposals? in
                        guard let project = proposals.first?.project, let workspace = project.workspace else {
                            return nil
                        }
                        let sorted = proposals.sorted {
                            $0.issueKey.localizedStandardCompare($1.issueKey) == .orderedAscending
                        }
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
        /// When the title was taken, so the latest stretch's wins.
        private var titleAt = Date.distantPast

        init(start: Date) {
            self.start = start
        }

        mutating func add(_ length: TimeInterval, at start: Date, stretch: WorkStretch, isCut: Bool) {
            seconds += length
            self.start = min(self.start, start)
            self.isCut = self.isCut || isCut
            if let title = stretch.issueTitle, stretch.start >= titleAt {
                self.title = title
                titleAt = stretch.start
            }
        }
    }
}

public extension ProposedTime.Proposal {
    /// Puts the proposal's ``total`` into its day's time review, as proposed
    /// time on the project's row of the issue, and saves it. Nothing is sent.
    ///
    /// The row starts fresh, as a merged one does: his own number and his
    /// left-out choice go, so the row sends what it tracked and what he
    /// accepted. His comment stays. Time accepted for the issue that day
    /// already, such as another issue's that a relink moved there, stays:
    /// the total is added to it, from the earlier start, at most a day, as a
    /// merged row keeps the sum of its tracked time.
    func accept(in context: ModelContext) throws {
        let (day, projectID, key) = (id.day, id.projectID, id.issueKey)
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
