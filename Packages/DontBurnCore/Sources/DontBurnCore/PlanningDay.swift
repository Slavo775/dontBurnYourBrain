import Foundation
import SwiftData

/// One day as Today plans it: the plan around the meetings that count, the
/// day's time off, the working day of the hours given, where an item can be
/// added, and the summary.
///
/// The whole day takes new items, from midnight to midnight. The working
/// hours stay the target and the day-off rules, and only say where free
/// time is drawn and which block lies outside them.
///
/// A snapshot, like ``DayPlan``: read it again after a change. Time off he
/// worked anyway is left out, as it is off no longer, and so are the meetings
/// of a workspace that is off, as Today marks them "not counted". With no
/// calendar the day has no meetings and no Out of office, so the whole day is
/// one free stretch and only a day off by hand is off.
public struct PlanningDay {
    /// A free stretch of the day where a click or a drag adds an item.
    public struct Opening: Identifiable {
        /// From its start, ``DayPlan/now`` or later, to the next thing in the
        /// way, or the day's end.
        public let interval: DateInterval
        /// Its parts inside the working day while some workspace is not off,
        /// each at least ``DayPlanner/step`` long, in order: where Today draws
        /// it dashed. The rest takes a click or a drag as well, undrawn.
        public let workingParts: [DateInterval]

        /// Its end, which stays while ``DayPlan/now`` moves its start on.
        public var id: Date {
            interval.end
        }

        /// Where its new items may start: its start, moved on as
        /// ``PlanningDay/start(in:)`` says, so on the next quarter hour after now.
        public var earliestStart: Date {
            PlanningDay.start(in: interval)
        }

        /// The time a press at `press` dragged to `pointer` chooses: from the
        /// quarter hour the press lies in, down or up to the quarter hour
        /// nearest the pointer, at least ``DayPlanner/step`` long, and never
        /// past the opening, so it stops at the edge of the meeting, the
        /// planned item or the running block next to it, either way. A press
        /// that did not move chooses its own quarter hour, as a click does.
        /// Where the opening leaves less than a step, it chooses all it has.
        public func span(from press: Date, to pointer: Date) -> DateInterval {
            let step = TimeInterval(DayPlanner.step * 60)
            let low = earliestStart, high = interval.end
            func clamped(_ date: Date) -> Date {
                min(max(date, low), high)
            }
            // Every time zone in use lies a whole number of quarter hours off
            // UTC, so a quarter hour since 1970 is a quarter hour on the clock.
            func quarter(_ date: Date, _ rule: FloatingPointRoundingRule) -> Date {
                Date(timeIntervalSince1970: (date.timeIntervalSince1970 / step).rounded(rule) * step)
            }
            let pressed = quarter(press, .down)
            let pointed = quarter(pointer, .toNearestOrAwayFromZero)
            var start: Date, end: Date
            if pointer >= press {
                start = clamped(pressed)
                end = clamped(max(pointed, start + step))
            } else {
                end = clamped(pressed + step)
                start = clamped(min(pointed, end - step))
            }
            if end.timeIntervalSince(start) < step {
                end = min(start + step, high)
                start = max(min(start, end - step), low)
            }
            return DateInterval(start: start, end: end)
        }
    }

    /// The block a new item from a moment of free time starts as for one workspace.
    public struct BlockOffer: Identifiable {
        /// The workspace, active and not off at ``start``.
        public let workspace: Workspace
        /// Where the block starts.
        public let start: Date
        /// Its length: the workspace's default, cut to the free time and to
        /// the workspace's next time off.
        public let minutes: Int

        /// The workspace's identifier.
        public var id: UUID {
            workspace.id
        }
    }

    /// The plan, checked against the meetings that count. Pass its
    /// ``DayPlan/day`` to ``DayPlanner``.
    public let plan: DayPlan
    /// The working day of the hours given, clipped to the day.
    public let workingDay: DateInterval
    /// The stretches of the day when every active workspace is off, in
    /// order. None without an active workspace.
    public let everyoneOff: [DateInterval]
    /// The active workspaces, in their order.
    public let workspaces: [Workspace]
    /// The day's time off, without what he worked anyway.
    let timeOff: TimeOffDay
    /// The hours of the working day, which the whole day off is read during.
    let workingHours: WorkingHours

    /// The plan of `day`, read from `context` at `now`, with the working day
    /// of `workingHours`. `day` holds the day's meetings and Out of office
    /// entries, or none without a calendar.
    public init(_ day: MeetingDay, workingHours: WorkingHours, in context: ModelContext, now: Date) throws {
        let timeOff = try TimeOffDay(day, in: context).withoutWorkedAnyway
        let plan = try DayPlan(timeOff.countedDay, in: context, now: now)
        let workspaces = try WorkspaceRoster(context: context).activeWorkspaces()
        // Each workspace's free time; what none of them has free is off for everyone.
        let free = workspaces.flatMap { DayPlan.stretches(of: day.bounds, outside: timeOff.offTimes(of: $0.id)) }
        self.plan = plan
        self.timeOff = timeOff
        self.workingHours = workingHours
        self.workspaces = workspaces
        workingDay = plan.clipped(workingHours.interval(on: day, in: day.calendar))
        everyoneOff = workspaces.isEmpty ? [] : DayPlan.stretches(of: day.bounds, outside: free)
    }

    /// Where a click or a drag adds an item: the plan's gaps in the whole
    /// day, from ``DayPlan/now`` on, at least ``DayPlanner/step`` long, each
    /// with its parts in the working time, which Today draws.
    public var openings: [Opening] {
        let least = TimeInterval(DayPlanner.step * 60)
        let working = DayPlan.stretches(of: workingDay, outside: everyoneOff)
        return plan.gaps(in: plan.day.bounds)
            .filter { $0.duration >= least }
            .map { free in
                Opening(
                    interval: free,
                    workingParts: working.compactMap { $0.intersection(with: free) }.filter { $0.duration >= least },
                )
            }
    }

    /// The working hours that apply to a block of `workspace`, which its
    /// note "Outside your working hours" names: the day's hours from
    /// Settings, General, for every workspace until each has its own.
    public func hours(for _: Workspace?) -> WorkingHours {
        workingHours
    }

    /// Whether `interval`, a block of `workspace`, lies partly or wholly
    /// outside the working hours that apply to it on this day, see
    /// ``hours(for:)``. Nothing refuses it for that: Today only says so.
    public func isOutsideHours(_ interval: DateInterval, of workspace: Workspace?) -> Bool {
        let hours = hours(for: workspace).interval(on: plan.day, in: plan.day.calendar)
        return interval.start < hours.start || interval.end > hours.end
    }

    /// What the form opens with for `item`: a block of the first active
    /// workspace not off at its start, in their order, or of the first one
    /// when all are, with no project, no issue and the workspace's rhythm,
    /// or a break with no name when `item` asks for one or there is no
    /// workspace. Its length is the one drawn, else the workspace's default
    /// cut to the free time and to its next time off, see ``offer(for:from:until:)``.
    public func draft(for item: NewPlanItem) -> PlanDraft {
        let workspace = offers(from: item.start, until: item.end).first?.workspace ?? workspaces.first
        let room = max(Int(item.end.timeIntervalSince(item.start) / 60), 0)
        let fallback = min(WorkspaceRoster.defaultBlockMinutes, room)
        let offered = workspace.map { offer(for: $0, from: item.start, until: item.end).minutes }
        return PlanDraft(
            isBreak: item.isBreak || workspace == nil, start: item.start, minutes: item.minutes ?? offered ?? fallback,
            workspace: workspace, project: nil, issue: nil, rhythm: .workspaceDefault, name: "",
        )
    }

    /// The block `workspace` starts as from `start` in free time that ends
    /// at `end`: its default length, cut to `end` and to its next time off
    /// after `start`.
    public func offer(for workspace: Workspace, from start: Date, until end: Date) -> BlockOffer {
        let off = timeOff.offTimes(of: workspace.id).first { $0.start > start }?.start
        let end = min(end, off ?? end)
        let minutes = min(workspace.defaultBlockMinutes, max(Int(end.timeIntervalSince(start) / 60), 0))
        return BlockOffer(workspace: workspace, start: start, minutes: minutes)
    }

    /// Whether the whole day is off, see ``TimeOffDay/isWholeDayOff(with:during:)``:
    /// "Day off" in place of "Planned 6:00 of 8:00".
    public var isDayOff: Bool {
        timeOff.isWholeDayOff(with: plan, during: workingHours)
    }

    /// The summary of the working day, its target without the hours when
    /// every workspace is off. See ``DayPlan/summary(of:leavingOut:)``.
    public func summary() throws -> DayPlan.Summary {
        try plan.summary(of: workingDay, leavingOut: everyoneOff)
    }

    /// The blocks a new item from `start` in free time that ends at `end`
    /// offers, one per active workspace not off at `start`, in their order,
    /// each as ``offer(for:from:until:)`` gives it, none of no length.
    func offers(from start: Date, until end: Date) -> [BlockOffer] {
        workspaces.compactMap { workspace in
            guard !timeOff.isOff(workspace.id, at: start) else { return nil }
            let offer = offer(for: workspace, from: start, until: end)
            return offer.minutes > 0 ? offer : nil
        }
    }

    /// Where a new item in `opening` may start first: its start moved on to
    /// the next quarter hour of the clock when that leaves a ``DayPlanner/step``,
    /// otherwise to the next whole minute.
    static func start(in opening: DateInterval) -> Date {
        /// Every time zone in use lies a whole number of quarter hours off UTC,
        /// so a quarter hour since 1970 is a quarter hour on the clock.
        func next(_ seconds: TimeInterval) -> Date {
            Date(timeIntervalSince1970: (opening.start.timeIntervalSince1970 / seconds).rounded(.up) * seconds)
        }
        let step = TimeInterval(DayPlanner.step * 60)
        let quarter = next(step)
        return opening.end.timeIntervalSince(quarter) >= step ? quarter : next(60)
    }
}

/// What Today calls the day it shows, see ``DayPlan/name(of:now:in:)``.
public enum PlanDayName: Equatable, Sendable {
    /// "Today".
    case today
    /// "Tomorrow".
    case tomorrow
    /// A later day, by its weekday's name, such as "Saturday".
    case weekday
}

public extension DayPlan {
    /// What Today calls the day that holds `day` at `now`, both read in
    /// `calendar`: today, tomorrow, or a later day by its weekday. An earlier
    /// day, which Today never shows, is today too.
    static func name(of day: Date, now: Date, in calendar: Calendar) -> PlanDayName {
        let today = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        guard day >= today.end else { return .today }
        return day < MeetingDay.bounds(ofDayContaining: today.end, in: calendar).end ? .tomorrow : .weekday
    }

    /// What "Plan tomorrow" calls ``nextWeekday(after:in:)`` from the day that
    /// holds `now`, read in `calendar`: tomorrow from Monday to Thursday, and
    /// by its weekday's name, "Plan Monday", from Friday to Sunday. On Sunday
    /// too, although Monday is tomorrow then, as the owner chose.
    static func nextWeekdayName(after now: Date, in calendar: Calendar) -> PlanDayName {
        // 2 is Monday and 5 Thursday.
        (2 ... 5).contains(calendar.component(.weekday, from: now)) ? .tomorrow : .weekday
    }

    /// The next day from Monday to Friday after the day that holds `date`,
    /// from its midnight: tomorrow, or Monday after a Friday, a Saturday or
    /// a Sunday. "Plan tomorrow" goes there. The weekdays are fixed, not the
    /// locale's weekend, and read in `calendar`.
    static func nextWeekday(after date: Date, in calendar: Calendar) -> Date {
        var day = MeetingDay.bounds(ofDayContaining: date, in: calendar).end
        // Three steps reach a weekday from any day.
        for _ in 0 ..< 3 {
            // 1 is Sunday and 7 Saturday.
            guard [1, 7].contains(calendar.component(.weekday, from: day)) else { return day }
            day = MeetingDay.bounds(ofDayContaining: day, in: calendar).end
        }
        return day
    }
}

/// The day Today shows and plans: today, or a later day its day buttons
/// and their keys chose. A later day that the clock reaches shows as today.
public struct ShownDay: Equatable, Sendable {
    /// A press of one of Today's day buttons, or of its keys.
    public enum Intent: Sendable {
        /// "Plan tomorrow" or "Plan Monday", ⇧⌘→: the next weekday after
        /// today, see ``DayPlan/nextWeekday(after:in:)``. Only while today
        /// shows, as the button does.
        case planNextWeekday
        /// ›, ⌘→: the day after the shown one.
        case nextDay
        /// "Today", ⌘T: today again.
        case today

        /// What ⌘→ asks, with ⇧ or without, whichever day button's shortcut
        /// took the key: ⇧⌘→ the next weekday, ⌘→ the day after the shown one.
        public init(rightArrowWithShift shift: Bool) {
            self = shift ? .planNextWeekday : .nextDay
        }
    }

    /// The later day chosen, from its midnight, or `nil` for today.
    private var later: Date?

    /// Today.
    public init() {}

    /// The later day shown at `now`, from its midnight, or `nil` while today
    /// shows. Both are read in `calendar`.
    public func laterDay(at now: Date, in calendar: Calendar) -> Date? {
        later.flatMap { $0 >= MeetingDay.bounds(ofDayContaining: now, in: calendar).end ? $0 : nil }
    }

    /// The day shown at `now`: the later day, or `now` itself while today shows.
    public func day(at now: Date, in calendar: Calendar) -> Date {
        laterDay(at: now, in: calendar) ?? now
    }

    /// Takes `intent` at `now`, the days read in `calendar`, and returns
    /// whether it took it. ``Intent/planNextWeekday`` does nothing while a
    /// later day shows.
    @discardableResult
    public mutating func press(_ intent: Intent, at now: Date, in calendar: Calendar) -> Bool {
        switch intent {
        case .planNextWeekday:
            guard laterDay(at: now, in: calendar) == nil else { return false }
            later = DayPlan.nextWeekday(after: now, in: calendar)
        case .nextDay:
            later = MeetingDay.bounds(ofDayContaining: day(at: now, in: calendar), in: calendar).end
        case .today:
            later = nil
        }
        return true
    }
}
