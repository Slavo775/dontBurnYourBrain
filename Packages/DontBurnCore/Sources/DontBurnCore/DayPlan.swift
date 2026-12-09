import Foundation
import SwiftData

/// The hours of the working day, the same on every day, such as 9:00 to 17:00.
///
/// The working day's length is the day's target. The hours are passed in, as
/// the time is.
public struct WorkingHours: Hashable, Sendable {
    /// When the working day starts, in minutes after midnight, such as 540 for 9:00.
    public let start: Int
    /// When the working day ends, in minutes after midnight, such as 1020 for
    /// 17:00. 1440 or more is the next midnight.
    public let end: Int

    /// The working day from `start` to `end`, each in minutes after midnight.
    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    /// The working day until the user sets his own in Settings, General:
    /// 9:00 to 17:00.
    public static let standard = WorkingHours(start: 9 * 60, end: 17 * 60)

    /// Whether the hours make a working day the setting takes: from midnight
    /// on, at least one ``DayPlanner/step`` long, ending by the next midnight.
    /// So the setting's steppers always have a quarter hour to move in.
    public var isValid: Bool {
        start >= 0 && end - start >= DayPlanner.step && end <= 24 * 60
    }

    /// The working day on `day`, as real instants: from its start to its end
    /// as the clock of `calendar` shows them that day, clipped to the day.
    ///
    /// Its length is the real time between them, so hours that hold the
    /// change of the clocks last an hour less or more. Hours that end before
    /// they start make an empty working day at their start.
    public func interval(on day: MeetingDay, in calendar: Calendar) -> DateInterval {
        let from = time(start, on: day.bounds, in: calendar)
        return DateInterval(start: from, end: max(from, time(end, on: day.bounds, in: calendar)))
    }

    /// The instant the clock of `calendar` shows `minutes` after midnight on `day`, clipped to the day.
    private func time(_ minutes: Int, on day: DateInterval, in calendar: Calendar) -> Date {
        guard minutes > 0 else { return day.start }
        guard minutes < 24 * 60 else { return day.end }
        let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day.start)
        return min(max(time ?? day.start, day.start), day.end)
    }
}

/// One day's plan: its planned blocks and planned breaks around its
/// meetings, and the running block, as the store holds them at a moment.
///
/// A snapshot, like ``DayLog``: read it again after a change. Change the plan
/// through ``DayPlanner``. Due, missed and in the way are derived from the
/// times and the stored states, never stored. An item that a meeting moved
/// onto after it was planned stays where it is: ``obstacle(for:)`` reports it,
/// and nothing moves, shortens or removes it. With no planned item,
/// ``blocks``, ``breaks`` and ``missed`` are empty, ``due`` is `nil`, and no
/// workspace has planned time.
public struct DayPlan {
    /// What lies in the way of a planned block's time. Each names only the
    /// time it takes, never a meeting's title.
    public enum Obstacle: Equatable, Sendable {
        /// A meeting that counts, from its start to its end.
        case meeting(DateInterval)
        /// The running block, as ``DayPlan/running`` gives it.
        case runningBlock(DateInterval)
        /// Another planned block, from its planned start for its planned minutes.
        case plannedBlock(DateInterval)
        /// A planned break, from its planned start for its planned minutes.
        case plannedBreak(DateInterval)
    }

    /// The day, from midnight to midnight, with its meetings.
    public let day: MeetingDay
    /// The moment the plan was read at.
    public let now: Date
    /// The planned blocks that lie at least partly inside the day, by planned
    /// start. Missed ones stay, as the plan keeps them.
    public let blocks: [TimeBlock]
    /// The planned breaks that lie at least partly inside the day, by
    /// planned start, started ones too, as the plan keeps them.
    public let breaks: [PlannedBreak]
    /// The time the running block takes, from its start to its planned end at
    /// ``now`` as ``TimerEngine`` derives it, so a pause moves its end later,
    /// or `nil` when no block runs.
    public let running: DateInterval?
    /// The running block's workspace, whose planned time counts ``running``.
    let runningWorkspace: Workspace?
    let context: ModelContext

    /// The plan of `day`, read from `context` as it stands at `now`.
    ///
    /// Reading changes nothing: a block past its end is not settled here.
    public init(_ day: MeetingDay, in context: ModelContext, now: Date) throws {
        let planned = TimeBlockState.planned.rawValue
        let dayStart = day.bounds.start
        let dayEnd = day.bounds.end
        // ponytail: reads every planned block that starts before the day ends,
        // missed ones of earlier days too. Bound the start when they pile up.
        blocks = try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.stateRaw == planned && $0.plannedStart < dayEnd },
            sortBy: [SortDescriptor(\.plannedStart)],
        )).filter { $0.plannedStart >= dayStart || $0.plannedInterval.end > dayStart }
        // A break lies inside its day, at most 25 hours long, so one that
        // reaches into this day starts less than that before it.
        let earliest = dayStart.addingTimeInterval(-25 * 60 * 60)
        breaks = try context.fetch(FetchDescriptor<PlannedBreak>(
            predicate: #Predicate { $0.plannedStart < dayEnd && $0.plannedStart > earliest },
            sortBy: [SortDescriptor(\.plannedStart)],
        )).filter { $0.plannedStart >= dayStart || $0.plannedInterval.end > dayStart }
        let engine = TimerEngine(context: context)
        let runningBlock = try engine.runningBlock()
        running = runningBlock.map { block in
            DateInterval(start: block.plannedStart, end: max(block.plannedStart, engine.plannedEnd(of: block, at: now)))
        }
        runningWorkspace = runningBlock?.workspace
        self.day = day
        self.now = now
        self.context = context
    }

    /// The planned block due at ``now``, the earliest when several are, or
    /// `nil`. See ``SchemaV3/TimeBlock/isDue(at:)``.
    public var due: TimeBlock? {
        blocks.first { $0.isDue(at: now) }
    }

    /// The planned blocks missed by ``now``, by planned start. See
    /// ``SchemaV3/TimeBlock/isMissed(at:)``.
    public var missed: [TimeBlock] {
        blocks.filter { $0.isMissed(at: now) }
    }

    /// Whether nothing is planned on the day: no planned block and no planned break.
    public var isEmpty: Bool {
        blocks.isEmpty && breaks.isEmpty
    }

    /// What lies in the way of `block`'s planned time: the first meeting that
    /// overlaps it, else the running block, else the first other planned
    /// block, else the first planned break, or `nil` when nothing does.
    /// Touching is not overlapping.
    public func obstacle(for block: TimeBlock) -> Obstacle? {
        obstacle(to: block.plannedInterval, ignoring: block.persistentModelID)
    }

    /// What lies in the way of `plannedBreak`'s planned time, as
    /// ``obstacle(for:)`` checks a block's, leaving the break itself out.
    public func obstacle(for plannedBreak: PlannedBreak) -> Obstacle? {
        obstacle(to: plannedBreak.plannedInterval, ignoring: plannedBreak.persistentModelID)
    }

    /// What lies in the way of `interval`, as ``obstacle(for:)`` checks it,
    /// leaving the planned item `ignored` out.
    func obstacle(to interval: DateInterval, ignoring ignored: PersistentIdentifier?) -> Obstacle? {
        if let meeting = day.meetings.first(where: { overlap($0.start, $0.end, interval) }) {
            return .meeting(DateInterval(start: meeting.start, end: meeting.end))
        }
        if let running, overlap(running.start, running.end, interval) {
            return .runningBlock(running)
        }
        let other = blocks.first { other in
            other.persistentModelID != ignored && overlap(other.plannedStart, other.plannedInterval.end, interval)
        }
        if let other {
            return .plannedBlock(other.plannedInterval)
        }
        let pause = breaks.first { other in
            other.persistentModelID != ignored && overlap(other.plannedStart, other.plannedInterval.end, interval)
        }
        return pause.map { .plannedBreak($0.plannedInterval) }
    }

    /// The stretches of `workingDay` that have no plan, in order: from ``now``,
    /// or the working day's start when it is later, to the working day's end,
    /// the times no meeting, planned block, planned break or running block takes.
    ///
    /// The working day is clipped to the day. A day that is over has none.
    public func gaps(in workingDay: DateInterval) -> [DateInterval] {
        let window = clipped(workingDay)
        let from = max(now, window.start)
        guard from < window.end else { return [] }
        return Self.stretches(of: DateInterval(start: from, end: window.end), outside: taken)
    }

    /// The times a meeting, a planned item or the running block takes.
    private var taken: [DateInterval] {
        day.busy + blocks.map(\.plannedInterval) + breaks.map(\.plannedInterval) + (running.map { [$0] } ?? [])
    }

    /// `workingDay` clipped to the day, empty at the nearer end when it lies outside.
    func clipped(_ workingDay: DateInterval) -> DateInterval {
        let start = min(max(workingDay.start, day.bounds.start), day.bounds.end)
        return DateInterval(start: start, end: max(start, min(workingDay.end, day.bounds.end)))
    }

    /// The stretches of `window` that none of `taken` overlaps, in order.
    static func stretches(of window: DateInterval, outside taken: [DateInterval]) -> [DateInterval] {
        var cursor = window.start
        var free: [DateInterval] = []
        for stretch in taken.sorted(by: { $0.start < $1.start }) where stretch.end > cursor {
            guard stretch.start < window.end else { break }
            if stretch.start > cursor {
                free.append(DateInterval(start: cursor, end: stretch.start))
            }
            cursor = stretch.end
        }
        if cursor < window.end {
            free.append(DateInterval(start: cursor, end: window.end))
        }
        return free
    }

    /// The time `taken` covers inside `window`, each moment once.
    static func covered(by taken: [DateInterval], within window: DateInterval) -> TimeInterval {
        window.duration - stretches(of: window, outside: taken).reduce(0) { $0 + $1.duration }
    }
}

public extension DayPlan {
    /// The numbers of the plan's summary for one working day, in seconds.
    ///
    /// Each number but ``breaks`` and ``outsideHours`` counts only what lies
    /// inside the working day, and each counts each moment once: times that
    /// overlap within one number are not added twice.
    struct Summary {
        /// The day's target: the working day's length, without the hours
        /// left out, those when every workspace is off.
        public let target: TimeInterval
        /// The time of the working day something covers, each moment once:
        /// a meeting that counts, a planned block or break, the running block
        /// from its start to its planned end, or a work entry up to ``DayPlan/now``.
        /// Without the hours left out of ``target``, so it never exceeds it.
        /// "Planned 6:00 of 8:00" reads it against ``target``.
        public let planned: TimeInterval
        /// The time the meetings that count take.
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
        /// day it lies, each moment once. It is in no workspace's time.
        public let breaks: TimeInterval
        /// The time planned blocks take outside the working day, each moment
        /// once, which ``planned`` and each workspace's planned time leave out.
        /// Breaks and the running block are not in it.
        public let outsideHours: TimeInterval
    }

    /// One workspace's planned and done time in a working day, in seconds,
    /// each moment once.
    struct WorkspaceTime: Identifiable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// The time its planned blocks take, missed ones included, and its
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
        let window = clipped(workingDay)
        let doneWindow = DateInterval(start: window.start, end: max(window.start, min(window.end, now)))
        var workspaces: [PersistentIdentifier: Workspace] = [:]
        var planned: [PersistentIdentifier: [DateInterval]] = [:]
        var done: [PersistentIdentifier: [DateInterval]] = [:]
        for block in blocks {
            guard let workspace = block.workspace else { continue }
            workspaces[workspace.persistentModelID] = workspace
            planned[workspace.persistentModelID, default: []].append(block.plannedInterval)
        }
        if let running, let workspace = runningWorkspace {
            workspaces[workspace.persistentModelID] = workspace
            planned[workspace.persistentModelID, default: []].append(running)
        }
        for entry in try workEntries(touching: doneWindow) {
            guard let workspace = entry.workspace else { continue }
            workspaces[workspace.persistentModelID] = workspace
            let end = max(entry.start, entry.end ?? now)
            done[workspace.persistentModelID, default: []].append(DateInterval(start: entry.start, end: end))
        }
        let times = workspaces
            .map { id, workspace in
                WorkspaceTime(
                    workspace: workspace,
                    planned: Self.covered(by: planned[id] ?? [], within: window),
                    done: Self.covered(by: done[id] ?? [], within: doneWindow),
                )
            }
            .filter { $0.planned > 0 || $0.done > 0 }
            .sorted { $0.workspace.isListed(before: $1.workspace) }
        let covered = taken + done.values.flatMap(\.self)
        // The working day without the hours left out, which nothing counts in.
        let counted = Self.stretches(of: window, outside: offTimes)
        let blockTimes = blocks.map(\.plannedInterval)
        return Summary(
            target: counted.reduce(0) { $0 + $1.duration },
            planned: counted.reduce(0) { $0 + Self.covered(by: covered, within: $1) },
            meetings: Self.covered(by: day.busy, within: window),
            workspaces: times,
            unplanned: gaps(in: window).flatMap { Self.stretches(of: $0, outside: offTimes) }
                .reduce(0) { $0 + $1.duration },
            breaks: Self.covered(by: breaks.map(\.plannedInterval), within: day.bounds),
            outsideHours: Self.stretches(of: day.bounds, outside: [window])
                .reduce(0) { $0 + Self.covered(by: blockTimes, within: $1) },
        )
    }

    /// The work entries that lie at least partly inside `window`, running ones included.
    private func workEntries(touching window: DateInterval) throws -> [TimeEntry] {
        guard window.duration > 0 else { return [] }
        let work = TimeEntryKind.work.rawValue
        let from = window.start
        let until = window.end
        return try context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { entry in
            if let end = entry.end {
                entry.kindRaw == work && entry.start < until && end > from
            } else {
                entry.kindRaw == work && entry.start < until
            }
        }))
    }
}

/// Whether the time from `start` to `end` overlaps `interval`. Touching is not overlapping.
private func overlap(_ start: Date, _ end: Date, _ interval: DateInterval) -> Bool {
    start < interval.end && interval.start < end
}

public extension TimeBlock {
    /// Whether the block is planned and due at `moment`: from its planned
    /// start until its planned end.
    ///
    /// Derived from the times and the stored state, never stored. The app
    /// only asks then. A block started by hand meanwhile leaves this one
    /// planned, so it is missed after its end.
    func isDue(at moment: Date) -> Bool {
        isPlanned && plannedStart <= moment && moment < plannedInterval.end
    }

    /// Whether the block is planned and missed by `moment`: it was never
    /// started, and its planned end is past. It stays on the plan.
    func isMissed(at moment: Date) -> Bool {
        isPlanned && plannedInterval.end <= moment
    }
}

extension TimeBlock {
    /// Whether the stored state is planned. ``state`` reads an unknown stored
    /// value as planned too, but such a block is not on the plan.
    var isPlanned: Bool {
        stateRaw == TimeBlockState.planned.rawValue
    }

    /// The time a block that has not started takes: from its planned start
    /// for its planned minutes, none when they are zero or less.
    var plannedInterval: DateInterval {
        DateInterval(start: plannedStart, duration: max(0, TimeInterval(plannedMinutes) * 60))
    }
}
