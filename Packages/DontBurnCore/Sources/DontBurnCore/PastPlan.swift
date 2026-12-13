import Foundation
import SwiftData

/// A past day's plan as it stood at the end of the day, beside what was
/// tracked, as History compares them.
///
/// A snapshot, like ``DayPlan``: read it again after a change. The plan is
/// every block planned for the day: a block started from the plan at the plan
/// it kept, see ``SchemaV9/TimeBlock/keptPlannedStart``, and a block still
/// planned at its planned time, missed once its planned end has passed. A
/// block started by hand, and every block started before version 9, kept no
/// plan, so it is not on the plan and its work is unplanned. A block removed
/// from the plan is gone. Nothing here changes the plan.
public struct PastPlan {
    /// One block of the day's plan, at its planned time.
    public struct Block: Identifiable {
        /// The stored block.
        public let block: TimeBlock
        /// When it was planned: the plan it kept when it was started, or its
        /// planned time while it is still planned. Whole, not clipped to the day.
        public let interval: DateInterval
        /// Whether it was never started and its planned end has passed.
        public let isMissed: Bool

        /// The block's identifier.
        public var id: UUID {
            block.id
        }
    }

    /// The day, from its midnight to the next.
    public let bounds: DateInterval
    /// The working day from its first start to its last end, holes
    /// included, clipped to the day: each active workspace's hours as they
    /// are now, or the day's hours given for one without.
    public let workingDay: DateInterval
    /// The blocks of the plan that lie at least partly inside the day, by planned start.
    public let blocks: [Block]
    /// Whether History compares the day: it is over, it has a plan, and it
    /// is not off as a whole by ``TimeOffDay/isWholeDayOff(with:during:)``,
    /// with the time off he worked anyway left out. Otherwise History shows
    /// the day as it did before the plan.
    public let compares: Bool
    /// The numbers of the day.
    public let comparison: PlanComparison

    /// The plan of `day`, read from `context` at `now`, beside `log`, the
    /// same day's entries. `day` holds its Out of office entries, or none
    /// without a calendar. The whole day off is read during each workspace's
    /// own hours, or `workingHours`, the day's hours, for one without.
    public init(
        _ day: MeetingDay, log: DayLog, workingHours: WorkingHours, in context: ModelContext, now: Date,
    ) throws {
        try self.init(
            day, log: log, candidates: Self.blocks(touching: day.bounds, in: context),
            ownHours: Self.ownHours(in: context), workingHours: workingHours, in: context, now: now,
        )
    }

    /// The plan of `day` as ``init(_:log:workingHours:in:now:)`` reads it,
    /// its blocks taken from `candidates`, with `ownHours` those of
    /// ``ownHours(in:)``.
    init(
        _ day: MeetingDay, log: DayLog, candidates: [TimeBlock], ownHours: [WorkingHours?],
        workingHours: WorkingHours, in context: ModelContext, now: Date,
    ) throws {
        let bounds = day.bounds
        let blocks = candidates
            .compactMap { block -> Block? in
                let interval: DateInterval
                if let kept = block.keptPlan {
                    interval = kept
                } else if block.isPlanned {
                    interval = block.plannedInterval
                } else {
                    return nil
                }
                guard interval.duration > 0, interval.start < bounds.end, interval.end > bounds.start else {
                    return nil
                }
                return Block(block: block, interval: interval, isMissed: block.isMissed(at: now))
            }
            .sorted { $0.interval.start < $1.interval.start }
        let isOver = bounds.end <= now
        // The time off is read only for a day that could compare.
        let isDayOff = try isOver && !blocks.isEmpty && TimeOffDay(day, in: context).withoutWorkedAnyway
            .isWholeDayOff(planning: Set(blocks.compactMap { $0.block.workspace?.id }), during: workingHours)
        self.bounds = bounds
        self.blocks = blocks
        compares = isOver && !blocks.isEmpty && !isDayOff
        comparison = PlanComparison(blocks, log: log, within: bounds)
        workingDay = workingHours.span(of: workingHours.workingDay(of: ownHours, on: day), on: day)
    }

    /// The own working hours of each active workspace in `context`, `nil`
    /// for one without, see ``SchemaV10/Workspace/workingHours``.
    static func ownHours(in context: ModelContext) throws -> [WorkingHours?] {
        try WorkspaceRoster(context: context).activeWorkspaces().map(\.workingHours)
    }

    /// The blocks that may lie on the plan of `interval`: those started from
    /// the plan, and those still planned, whose planned start lies before
    /// its end and at most a day before its start. Only blocks of kind work,
    /// so a planned break never counts.
    static func blocks(touching interval: DateInterval, in context: ModelContext) throws -> [TimeBlock] {
        // ponytail: a plan lies inside its day, so a day before is room enough.
        // Widen it if blocks may ever be planned across midnight.
        let from = interval.start.addingTimeInterval(-86400)
        let until = interval.end
        let planned = TimeBlockState.planned.rawValue
        let work = TimeEntryKind.work.rawValue
        let started = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { block in
            if let start = block.keptPlannedStart {
                block.kindRaw == work && start < until && start > from
            } else {
                false
            }
        }))
        let still = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate {
            $0.kindRaw == work && $0.stateRaw == planned && $0.plannedStart < until && $0.plannedStart > from
        }))
        return started + still
    }
}

/// Planned against done per workspace, and the work that had no plan: one
/// past day's, or the sum of several days'. Every number is in seconds.
public struct PlanComparison {
    /// One workspace's planned and done time.
    public struct WorkspaceTime: Identifiable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// The time its blocks were planned for, inside the day and each
        /// moment once, see ``PastPlan/blocks``.
        public let planned: TimeInterval
        /// Its work and meeting time, as the Work column of History's table
        /// counts it, see ``Tally/work``.
        public let done: TimeInterval

        /// The workspace's identifier.
        public var id: PersistentIdentifier {
            workspace.persistentModelID
        }
    }

    /// Each workspace with planned or done time: active ones in their order,
    /// then archived ones.
    public let workspaces: [WorkspaceTime]
    /// The work that had no plan: the work entries with no block, or whose
    /// block kept no plan, in whole minutes per entry as the day view counts
    /// them. Breaks and meeting entries are never unplanned.
    public let unplanned: TimeInterval

    /// The comparison of one day, `bounds`, of `blocks` against `log`.
    init(_ blocks: [PastPlan.Block], log: DayLog, within bounds: DateInterval) {
        var workspaces: [PersistentIdentifier: Workspace] = [:]
        var planned: [PersistentIdentifier: [DateInterval]] = [:]
        for block in blocks {
            guard let workspace = block.block.workspace else { continue }
            workspaces[workspace.persistentModelID] = workspace
            planned[workspace.persistentModelID, default: []].append(block.interval)
        }
        var done: [PersistentIdentifier: TimeInterval] = [:]
        for total in RangeTotals.tally([log]).totals {
            workspaces[total.id] = total.workspace
            done[total.id] = total.time.work
        }
        self.workspaces = Self.ordered(workspaces.map { id, workspace in
            WorkspaceTime(
                workspace: workspace, planned: DayPlan.covered(by: planned[id] ?? [], within: bounds),
                done: done[id] ?? 0,
            )
        })
        unplanned = log.items
            .filter { $0.counts && $0.entry.kind == .work && $0.entry.block?.keptPlan == nil }
            .reduce(0) { $0 + $1.length }
    }

    /// The sum of `comparisons`, per workspace.
    init(summing comparisons: [PlanComparison]) {
        var sums: [PersistentIdentifier: WorkspaceTime] = [:]
        for time in comparisons.flatMap(\.workspaces) {
            let sum = sums[time.id]
            sums[time.id] = WorkspaceTime(
                workspace: time.workspace, planned: (sum?.planned ?? 0) + time.planned,
                done: (sum?.done ?? 0) + time.done,
            )
        }
        workspaces = Self.ordered(Array(sums.values))
        unplanned = comparisons.reduce(0) { $0 + $1.unplanned }
    }

    /// History's comparison of a week or a month: the sum of the days of
    /// `logs` that compare, see ``PastPlan/compares``, or `nil` when none
    /// does. So today, a day with no plan and a day off as a whole are left
    /// out. Each day's Out of office entries come from `meetings`, and a day
    /// missing there has none, as without a calendar.
    public init?(
        days logs: [DayLog], meetings: [MeetingDay], workingHours: WorkingHours, in context: ModelContext,
        now: Date, calendar: Calendar,
    ) throws {
        guard let first = logs.map(\.day).min(), let last = logs.map(\.day).max() else { return nil }
        let candidates = try PastPlan.blocks(
            touching: DateInterval(start: first, end: MeetingDay.bounds(ofDayContaining: last, in: calendar).end),
            in: context,
        )
        let ownHours = try PastPlan.ownHours(in: context)
        let compared = try logs.compactMap { log -> PlanComparison? in
            let day = meetings.first { $0.bounds.start == log.day }
                ?? MeetingDay(log.day, in: calendar, events: [], choices: CalendarChoices([]))
            let plan = try PastPlan(
                day, log: log, candidates: candidates, ownHours: ownHours, workingHours: workingHours, in: context,
                now: now,
            )
            return plan.compares ? plan.comparison : nil
        }
        guard !compared.isEmpty else { return nil }
        self.init(summing: compared)
    }

    /// `times` in the one order of the Day view, Week and Month, without
    /// those that have neither planned nor done time.
    private static func ordered(_ times: [WorkspaceTime]) -> [WorkspaceTime] {
        times.filter { $0.planned > 0 || $0.done > 0 }.sorted { $0.workspace.isListed(before: $1.workspace) }
    }
}

extension TimeBlock {
    /// The plan the block was started from, see ``SchemaV9/TimeBlock/keptPlannedStart``,
    /// or `nil` for a block started by hand, or one still planned.
    var keptPlan: DateInterval? {
        guard let start = keptPlannedStart, let minutes = keptPlannedMinutes else { return nil }
        return DateInterval(start: start, duration: max(0, TimeInterval(minutes) * 60))
    }
}
