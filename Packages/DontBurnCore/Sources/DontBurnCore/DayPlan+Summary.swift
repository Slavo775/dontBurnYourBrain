import Foundation
import SwiftData

public extension DayPlan {
    /// The numbers of the plan's summary for one working day, in seconds.
    ///
    /// Each number but ``breaks`` and ``outsideHours`` counts only what lies
    /// inside the working day, and each counts each moment once: times that
    /// overlap within one number are not added twice.
    struct Summary {
        /// The day's target: the working day's length, without the hours
        /// left out. Today leaves out those when no workspace whose hours
        /// hold them is working, see ``PlanningDay/workingStretches``.
        public let target: TimeInterval
        /// The time of the working day something covers, each moment once:
        /// a meeting that counts, a planned block or break, the running block
        /// from its start to its planned end, or a work entry up to ``DayPlan/now``.
        /// Planned blocks and breaks count in the whole minutes Today shows
        /// them in, see ``Foundation/DateInterval/inWholeMinutes``, the rest
        /// at its own times. Without the hours left out of ``target``, so it
        /// never exceeds it. "Planned 6:00 of 8:00" reads it against ``target``.
        public let planned: TimeInterval
        /// The time the meetings that count take, but those a meeting slot
        /// counts in a workspace's plan, see ``DayPlan/meetingSlots``.
        public let meetings: TimeInterval
        /// The planned and done time of each workspace that has either,
        /// the running block's time too: active ones in their order, then
        /// archived ones.
        public let workspaces: [WorkspaceTime]
        /// The time left without a plan: the length of ``DayPlan/gaps(in:)``,
        /// from ``DayPlan/now`` on, so time that passed without a plan is not in
        /// it, without the hours left out of ``target``. A whole day off has none.
        public let unplanned: TimeInterval
        /// The time the planned breaks take, each one whole, wherever on the
        /// day it lies, each moment once, in the whole minutes Today shows
        /// them in, see ``Foundation/DateInterval/inWholeMinutes``. It is in
        /// no workspace's time.
        public let breaks: TimeInterval
        /// The time planned blocks take outside the working day, each moment
        /// once, which ``planned`` and each workspace's planned time leave out.
        /// Breaks and the running block are not in it. Each block's start and
        /// end count as the minute they lie in, see ``Foundation/Date/startOfMinute``,
        /// as Today shows them, so a block shown ending at the hours' end adds
        /// nothing, and each minute shown past it adds a whole minute.
        public let outsideHours: TimeInterval
    }

    /// One workspace's planned and done time in a working day, in seconds,
    /// each moment once.
    struct WorkspaceTime: Identifiable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// The time its planned blocks take, missed ones included, in the
        /// whole minutes Today shows them in, see ``Foundation/DateInterval/inWholeMinutes``,
        /// the meetings its meeting slots count, at their current times, and its
        /// running block from its start to its planned end, as ``DayPlan/running``
        /// gives it. The running block's tracked work also counts as done, and
        /// a block that ended counts only as done.
        public let planned: TimeInterval
        /// The time its work entries cover up to ``DayPlan/now``, from the
        /// timer or typed by hand. Breaks and meeting entries are not counted.
        public let done: TimeInterval

        /// The workspace's identifier.
        public var id: PersistentIdentifier {
            workspace.persistentModelID
        }
    }

    /// The summary of the plan for `workingDay`, clipped to the day, its
    /// target, planned and unplanned time without the time `offTimes` cover.
    /// A workspace's planned time
    /// counts its running block whole, so its row shows the day's plan as it
    /// stands. Done time is read from the store.
    func summary(of workingDay: DateInterval, leavingOut offTimes: [DateInterval] = []) throws -> Summary {
        try summary(of: [workingDay], leavingOut: offTimes)
    }

    /// The summary of the plan for the working day made of the stretches
    /// `workingDay`, in order and apart, as ``summary(of:leavingOut:)``
    /// reads one. Every number counts only what lies inside a stretch, so a
    /// hole between two, in nobody's hours, counts nowhere.
    func summary(of workingDay: [DateInterval], leavingOut offTimes: [DateInterval] = []) throws -> Summary {
        let windows = workingDay.map(clipped)
        let doneWindows = windows.map { DateInterval(start: $0.start, end: max($0.start, min($0.end, now))) }
        var workspaces: [PersistentIdentifier: Workspace] = [:]
        var planned: [PersistentIdentifier: [DateInterval]] = [:]
        var done: [PersistentIdentifier: [DateInterval]] = [:]
        let meetingTimes = meetingTimes
        // Planned blocks and breaks in the whole minutes Today shows, as
        // PlanningDay.isOutsideHours reads them, so seconds past a block's
        // end shown at the hours' end never make a row of "Outside hours",
        // and seconds a planned time is stored with never take a minute off
        // a row or the planned total. The rest counts at its own times.
        let blockTimes = blocks.map(\.plannedInterval.inWholeMinutes)
        let breakTimes = breaks.map(\.plannedInterval.inWholeMinutes)
        var plannedTimes = blocks.compactMap { block in
            block.workspace.map { ($0, block.plannedInterval.inWholeMinutes) }
        }
        if let running, let workspace = runningWorkspace {
            plannedTimes.append((workspace, running))
        }
        plannedTimes += meetingTimes.counted
        for (workspace, time) in plannedTimes {
            workspaces[workspace.persistentModelID] = workspace
            planned[workspace.persistentModelID, default: []].append(time)
        }
        for entry in try workEntries(touching: doneWindows) {
            guard let workspace = entry.workspace else { continue }
            workspaces[workspace.persistentModelID] = workspace
            let end = max(entry.start, entry.end ?? now)
            done[workspace.persistentModelID, default: []].append(DateInterval(start: entry.start, end: end))
        }
        // The time `taken` covers inside `windows`, each moment once.
        func coveredTime(by taken: [DateInterval], within windows: [DateInterval]) -> TimeInterval {
            windows.reduce(0) { $0 + Self.covered(by: taken, within: $1) }
        }
        let times = workspaces
            .map { id, workspace in
                WorkspaceTime(
                    workspace: workspace,
                    planned: coveredTime(by: planned[id] ?? [], within: windows),
                    done: coveredTime(by: done[id] ?? [], within: doneWindows),
                )
            }
            .filter { $0.planned > 0 || $0.done > 0 }
            .sorted { $0.workspace.isListed(before: $1.workspace) }
        // What `taken` holds, its planned blocks and breaks in whole minutes, and the work done.
        let covered = day.busy + (running.map { [$0] } ?? []) + blockTimes + breakTimes + done.values.flatMap(\.self)
        // The working day without the hours left out, which nothing counts in.
        let counted = windows.flatMap { Self.stretches(of: $0, outside: offTimes) }
        return Summary(
            target: counted.reduce(0) { $0 + $1.duration },
            planned: coveredTime(by: covered, within: counted),
            meetings: coveredTime(by: meetingTimes.others, within: windows),
            workspaces: times,
            unplanned: windows.flatMap(gaps(in:)).flatMap { Self.stretches(of: $0, outside: offTimes) }
                .reduce(0) { $0 + $1.duration },
            breaks: Self.covered(by: breakTimes, within: day.bounds),
            outsideHours: coveredTime(by: blockTimes, within: Self.stretches(of: day.bounds, outside: windows)),
        )
    }

    /// The times of the day's meetings, each whole: those a meeting slot
    /// counts in a workspace's plan, with the workspace, and the others.
    private var meetingTimes: (counted: [(Workspace, DateInterval)], others: [DateInterval]) {
        var counted: [(Workspace, DateInterval)] = []
        var others: [DateInterval] = []
        for meeting in day.meetings {
            let time = DateInterval(start: meeting.start, end: max(meeting.start, meeting.end))
            if let workspace = meetingSlots.workspace(for: meeting) {
                counted.append((workspace, time))
            } else {
                others.append(time)
            }
        }
        return (counted, others)
    }

    /// The work entries that lie at least partly inside any of `windows`, running ones included.
    private func workEntries(touching windows: [DateInterval]) throws -> [TimeEntry] {
        guard let from = windows.map(\.start).min(), let until = windows.map(\.end).max(), from < until else {
            return []
        }
        let work = TimeEntryKind.work.rawValue
        return try context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { entry in
            if let end = entry.end {
                entry.kindRaw == work && entry.start < until && end > from
            } else {
                entry.kindRaw == work && entry.start < until
            }
        }))
    }
}
