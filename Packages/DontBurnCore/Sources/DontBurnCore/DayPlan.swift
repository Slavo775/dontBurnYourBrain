import Foundation
import SwiftData

/// The hours of a working day, the same on every day, such as 9:00 to 17:00:
/// the day's hours of Settings, General, or a workspace's own, see
/// ``SchemaV10/Workspace/workingHours``.
///
/// The working day is every active workspace's hours, each moment once, and
/// its length is the day's target. The day's hours are passed in, as the
/// time is, and a workspace without its own works them.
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

    /// The working day on `day` of workspaces whose own hours are `own`,
    /// `nil` for one without, which works these hours instead: the stretches
    /// of the day inside anyone's hours, each read on the day's clock, in
    /// order, each moment once. Hours that overlap or touch make one
    /// stretch, and a time in nobody's hours is a hole between two. These
    /// hours alone when `own` is empty. Hours that make an empty working day
    /// add nothing, so there may be no stretch at all.
    func workingDay(of own: [WorkingHours?], on day: MeetingDay) -> [DateInterval] {
        let hours = own.isEmpty ? [self] : own.map { $0 ?? self }
        let free = DayPlan.stretches(of: day.bounds, outside: hours.map { $0.interval(on: day, in: day.calendar) })
        return DayPlan.stretches(of: day.bounds, outside: free)
    }

    /// From the first start of `workingDay`, stretches in order, to their
    /// last end, holes included, or these hours on `day` when it has none.
    func span(of workingDay: [DateInterval], on day: MeetingDay) -> DateInterval {
        guard let first = workingDay.first, let last = workingDay.last else {
            return interval(on: day, in: day.calendar)
        }
        return DateInterval(start: first.start, end: last.end)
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
/// onto after it was planned stays where it is until
/// ``DayPlanner/makeRoom(for:now:)`` makes room for the meeting, and for
/// good once he undid that: ``obstacle(for:)`` reports it. A block hidden
/// while meetings take all of its time is in no list. With no planned item,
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
    /// The planned blocks of workspaces, kind work, that lie at least partly
    /// inside the day, by planned start. Missed ones stay, as the plan keeps them.
    public let blocks: [TimeBlock]
    /// The planned breaks, blocks of kind break, that lie at least partly
    /// inside the day, by planned start, started ones too, as the plan keeps
    /// them. A block of a kind this version does not know is in neither list.
    public let breaks: [TimeBlock]
    /// The time the running block takes, from its start to its planned end at
    /// ``now`` as ``TimerEngine`` derives it, so a pause moves its end later,
    /// or `nil` when no block runs.
    public let running: DateInterval?
    /// The running block's workspace, whose planned time counts ``running``,
    /// or `nil` when no block runs.
    public let runningWorkspace: Workspace?
    /// The meeting slots that count the day's meetings toward a workspace's
    /// plan, which the summary reads. Never in ``blocks``: a slot is never
    /// due, missed, in the way or offered, and takes the meeting's time,
    /// which ``day`` holds already.
    public let meetingSlots: MeetingSlots
    let context: ModelContext

    /// The plan of `day`, read from `context` as it stands at `now`.
    ///
    /// Reading changes nothing: a block past its end is not settled here.
    public init(_ day: MeetingDay, in context: ModelContext, now: Date) throws {
        let planned = TimeBlockState.planned.rawValue
        let work = TimeEntryKind.work.rawValue
        let pause = TimeEntryKind.break.rawValue
        let dayStart = day.bounds.start
        let dayEnd = day.bounds.end
        // ponytail: reads every planned block that starts before the day ends,
        // missed ones of earlier days too. Bound the start when they pile up.
        blocks = try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.kindRaw == work && $0.stateRaw == planned && $0.plannedStart < dayEnd },
            sortBy: [SortDescriptor(\.plannedStart)],
        )).filter { $0.plannedStart >= dayStart || $0.plannedInterval.end > dayStart }
        // A break lies inside its day, at most 25 hours long, so one that
        // reaches into this day starts less than that before it.
        let earliest = dayStart.addingTimeInterval(-25 * 60 * 60)
        let hidden = TimeBlockState.hidden.rawValue
        breaks = try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate {
                $0.kindRaw == pause && $0.stateRaw != hidden && $0.plannedStart < dayEnd && $0.plannedStart > earliest
            },
            sortBy: [SortDescriptor(\.plannedStart)],
        )).filter { $0.plannedStart >= dayStart || $0.plannedInterval.end > dayStart }
        let engine = TimerEngine(context: context)
        let runningBlock = try engine.runningBlock()
        running = runningBlock.map { block in
            DateInterval(start: block.plannedStart, end: max(block.plannedStart, engine.plannedEnd(of: block, at: now)))
        }
        runningWorkspace = runningBlock?.workspace
        meetingSlots = try MeetingSlots(day, in: context)
        self.day = day
        self.now = now
        self.context = context
    }

    /// The planned block due at ``now``, the earliest when several are, or
    /// `nil`. See ``SchemaV16/TimeBlock/isDue(at:)``.
    public var due: TimeBlock? {
        blocks.first { $0.isDue(at: now) }
    }

    /// The planned blocks missed by ``now``, by planned start. See
    /// ``SchemaV16/TimeBlock/isMissed(at:)``.
    public var missed: [TimeBlock] {
        blocks.filter { $0.isMissed(at: now) }
    }

    /// Whether nothing is planned on the day: no planned block and no planned break.
    public var isEmpty: Bool {
        blocks.isEmpty && breaks.isEmpty
    }

    /// What lies in the way of `block`'s planned time, a planned block's or
    /// a planned break's, leaving the item itself out: the first meeting that
    /// overlaps it, else the running block, else the first other planned
    /// block, else the first planned break, or `nil` when nothing does.
    /// Touching is not overlapping, read in the whole minutes the plan shows:
    /// each time counts as the minute it lies in, so a neighbour that ends or
    /// starts a few seconds into that minute, as the running block does, only
    /// touches. A minute more overlaps.
    public func obstacle(for block: TimeBlock) -> Obstacle? {
        obstacle(to: block.plannedInterval, ignoring: block.persistentModelID)
    }

    /// What lies in the way of `interval`, as ``obstacle(for:)`` checks it,
    /// leaving the planned item `ignored` out, and every planned block when
    /// it `passesBlocks`, as an insert does.
    func obstacle(
        to interval: DateInterval, ignoring ignored: PersistentIdentifier?, passesBlocks: Bool = false,
    ) -> Obstacle? {
        if let meeting = day.meetings.first(where: { overlapInMinutes($0.start, $0.end, interval) }) {
            return .meeting(DateInterval(start: meeting.start, end: meeting.end))
        }
        if let running, overlapInMinutes(running.start, running.end, interval) {
            return .runningBlock(running)
        }
        let other = passesBlocks ? nil : blocks.first { other in
            other.persistentModelID != ignored
                && overlapInMinutes(other.plannedStart, other.plannedInterval.end, interval)
        }
        if let other {
            return .plannedBlock(other.plannedInterval)
        }
        let pause = breaks.first { other in
            other.persistentModelID != ignored
                && overlapInMinutes(other.plannedStart, other.plannedInterval.end, interval)
        }
        return pause.map { .plannedBreak($0.plannedInterval) }
    }

    /// The stretches of `workingDay` that have no plan, in order: from ``now``,
    /// or the working day's start when it is later, to the working day's end,
    /// the times no meeting, planned block, planned break or running block takes.
    ///
    /// The working day is clipped to the day. A day that is over has none.
    public func gaps(in workingDay: DateInterval) -> [DateInterval] {
        gaps(in: workingDay, outside: taken)
    }

    /// The stretches of `workingDay` from ``now`` on that none of `taken` overlaps, as ``gaps(in:)`` gives them.
    func gaps(in workingDay: DateInterval, outside taken: [DateInterval]) -> [DateInterval] {
        let window = clipped(workingDay)
        let from = max(now, window.start)
        guard from < window.end else { return [] }
        return Self.stretches(of: DateInterval(start: from, end: window.end), outside: taken)
    }

    /// The times a meeting, a planned item or the running block takes.
    var taken: [DateInterval] {
        fixed + blocks.map(\.plannedInterval)
    }

    /// The times a meeting, a planned break or the running block takes,
    /// which an insert never passes, unlike a planned block.
    var fixed: [DateInterval] {
        day.busy + breaks.map(\.plannedInterval) + (running.map { [$0] } ?? [])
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

/// Whether the time from `start` to `end` overlaps `interval`. Touching is not overlapping.
func overlap(_ start: Date, _ end: Date, _ interval: DateInterval) -> Bool {
    start < interval.end && interval.start < end
}

/// Whether the time from `start` to `end` overlaps `interval` in the whole
/// minutes the plan shows and is set in: each time counts as the minute it
/// lies in, see ``Foundation/Date/startOfMinute``. A running block's end, a
/// calendar's time or a start a few seconds past the minute shown would
/// otherwise turn a touch on screen into an overlap. Touching is not
/// overlapping, and a minute more overlaps.
func overlapInMinutes(_ start: Date, _ end: Date, _ interval: DateInterval) -> Bool {
    let minutes = DateInterval(start: interval.start.startOfMinute, end: interval.end.startOfMinute)
    return overlap(start.startOfMinute, end.startOfMinute, minutes)
}

public extension Date {
    /// The start of the minute it lies in, which the plan and Today's
    /// timeline read every time as, so that seconds past the minute shown
    /// never turn a touch into an overlap. Every time zone in use lies a
    /// whole number of minutes off UTC, so it is a minute on the clock too.
    var startOfMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}

public extension DateInterval {
    /// The interval in the whole minutes Today shows its times in: from the
    /// minute its start lies in to the minute its end lies in, see
    /// ``Foundation/Date/startOfMinute``. So a stretch shown from 9:00 to
    /// 9:30 lasts 30 minutes, whether it starts at 9:00:23 or ends at
    /// 9:30:40. Both ends round down, so its end is never before its start.
    var inWholeMinutes: DateInterval {
        DateInterval(start: start.startOfMinute, end: end.startOfMinute)
    }
}

public extension TimeBlock {
    /// Whether the block, or the break, is planned and due at `moment`: from
    /// its planned start until its planned end. A break that was started is
    /// not planned any longer, so it is not due.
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
    public var plannedInterval: DateInterval {
        DateInterval(start: plannedStart, duration: max(0, TimeInterval(plannedMinutes) * 60))
    }
}
