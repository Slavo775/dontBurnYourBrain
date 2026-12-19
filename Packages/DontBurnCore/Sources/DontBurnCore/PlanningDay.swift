import Foundation
import SwiftData

/// One day as Today plans it: the plan around the meetings that count, the
/// day's time off, the working day, where an item can be added, and the
/// summary.
///
/// The working day is the hours of every active workspace, each moment once:
/// each one's own, or the day's hours given for one without, so with no own
/// hours anywhere it is the day's hours alone. A moment in it is working time
/// only while some active workspace whose hours hold it is not off.
///
/// The whole day takes new items, from midnight to midnight. The working
/// time stays the target and the day-off rules, and only says where free
/// time is drawn. Each workspace's hours say which of its blocks lies
/// outside them.
///
/// A snapshot, like ``DayPlan``: read it again after a change. Time off he
/// worked anyway is left out, as it is off no longer, and so are the meetings
/// of a workspace that is off, as Today marks them "not counted". With no
/// calendar the day has no meetings and no Out of office, so the whole day is
/// one free stretch and only a day off by hand is off.
public struct PlanningDay {
    /// One part of an ``Opening`` as Today draws it, see ``Opening/parts``.
    public struct OpeningPart: Equatable {
        /// Its time.
        public let interval: DateInterval
        /// Whether it is one of the ``Opening/workingParts``, drawn dashed
        /// with its length. Otherwise it is drawn plain, with no words.
        public let isDashed: Bool
        /// Whether it ends at the day's end, the next midnight, which reads
        /// as the end of the day and not as 0:00.
        public let endsTheDay: Bool
    }

    /// A free stretch of the day where a click or a drag adds an item.
    public struct Opening: Identifiable {
        /// From its start, ``DayPlan/now`` or later, to the next thing in the
        /// way, or the day's end.
        public let interval: DateInterval
        /// Its parts in the working time, see ``PlanningDay/workingStretches``,
        /// each at least ``DayPlanner/step`` long, in order: where Today draws
        /// it dashed. The rest takes a click or a drag as well, undrawn.
        public let workingParts: [DateInterval]
        /// Where a drag from it may draw: the stretch around it, from
        /// ``DayPlan/now`` on, that no meeting, planned break or running block
        /// takes, so it passes over the planned blocks next to it, which the
        /// new item then splits, see ``DayPlanner/insert(_:on:now:)``.
        public let reach: DateInterval
        /// Whether it ends at the day's end, the end of the plan's day
        /// bounds, so on a day the clocks change too: the next midnight.
        public let endsTheDay: Bool

        /// Its end, which stays while ``DayPlan/now`` moves its start on.
        public var id: Date {
            interval.end
        }

        /// The whole ``interval`` in time order, as Today draws it: each of
        /// the ``workingParts`` dashed, and the time before, between and
        /// after them plain. A piece of working time shorter than
        /// ``DayPlanner/step`` is not dashed, so it is part of the plain
        /// time next to it. Only the last part can end the day.
        public var parts: [OpeningPart] {
            var parts: [OpeningPart] = []
            var start = interval.start
            func add(until end: Date, isDashed: Bool) {
                guard end > start else { return }
                let time = DateInterval(start: start, end: end), ends = endsTheDay && end >= interval.end
                parts.append(OpeningPart(interval: time, isDashed: isDashed, endsTheDay: ends))
                start = end
            }
            for part in workingParts {
                add(until: part.start, isDashed: false)
                add(until: part.end, isDashed: true)
            }
            add(until: interval.end, isDashed: false)
            return parts
        }

        /// Where its new items may start: its start, moved on as
        /// ``PlanningDay/start(in:)`` says, so on the next quarter hour after now.
        public var earliestStart: Date {
            PlanningDay.start(in: interval)
        }

        /// Where a drag over the ``reach`` may start first, as ``earliestStart`` says for the reach.
        var earliestReach: Date {
            PlanningDay.start(in: reach)
        }

        /// The time a press at `press` dragged to `pointer` chooses: from the
        /// quarter hour the press lies in, down or up to the quarter hour
        /// nearest the pointer, at least ``DayPlanner/step`` long, and never
        /// past the ``reach``, so it passes over a planned block and stops at
        /// the edge of the meeting, the planned break or the running block
        /// next to it, either way. A press that did not move chooses its own
        /// quarter hour, as a click does. Where the reach leaves less than a
        /// step, it chooses all it has.
        public func span(from press: Date, to pointer: Date) -> DateInterval {
            let step = TimeInterval(DayPlanner.step * 60)
            let low = earliestReach, high = reach.end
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
        /// The workspace, active.
        public let workspace: Workspace
        /// Where the block starts.
        public let start: Date
        /// Its length: the workspace's default, cut to the free time and to
        /// the workspace's next time off, never to the end of its hours.
        public let minutes: Int

        /// The workspace's identifier.
        public var id: UUID {
            workspace.id
        }
    }

    /// The plan, checked against the meetings that count. Pass its
    /// ``DayPlan/day`` to ``DayPlanner``.
    public let plan: DayPlan
    /// The working day from its first start to its last end, holes and
    /// time off included, clipped to the day: where Today's timeline opens.
    /// The day's hours when the working day is empty.
    public let workingDay: DateInterval
    /// The working time, see ``TimeOffDay/workingTime(during:)``: the
    /// stretches of the day, in order and apart, when some active workspace
    /// whose hours hold them is not off. With no own hours anywhere, the
    /// day's hours without the times every active workspace is off.
    public let workingStretches: [DateInterval]
    /// The active workspaces, in their order.
    public let workspaces: [Workspace]
    /// What each meeting that counts offers at ``DayPlan/now``, which the
    /// timeline's keys reach, see ``PlanChoice``.
    public let meetingOffers: MeetingOffers
    /// The day's time off, without what he worked anyway.
    let timeOff: TimeOffDay
    /// The day's hours, for a workspace without its own.
    let workingHours: WorkingHours

    /// The plan of `day`, read from `context` at `now`, with `workingHours`
    /// as the day's hours, for a workspace without its own. `day` holds the
    /// day's meetings and Out of office entries, or none without a calendar.
    public init(_ day: MeetingDay, workingHours: WorkingHours, in context: ModelContext, now: Date) throws {
        let timeOff = try TimeOffDay(day, in: context).withoutWorkedAnyway
        let plan = try DayPlan(timeOff.countedDay, in: context, now: now)
        self.plan = plan
        self.timeOff = timeOff
        self.workingHours = workingHours
        workspaces = try WorkspaceRoster(context: context).activeWorkspaces()
        meetingOffers = try MeetingOffers(timeOff, in: context, now: now)
        workingStretches = timeOff.workingTime(during: workingHours)
        workingDay = plan.clipped(workingHours.span(of: timeOff.workingDay(of: nil, during: workingHours), on: day))
    }

    /// Where a click or a drag adds an item: the plan's gaps in the whole
    /// day, from ``DayPlan/now`` on, at least ``DayPlanner/step`` long, each
    /// with its parts in the working time, see ``workingStretches``, which
    /// Today draws.
    public var openings: [Opening] {
        let least = TimeInterval(DayPlanner.step * 60)
        let reaches = plan.gaps(in: plan.day.bounds, outside: plan.fixed)
        return plan.gaps(in: plan.day.bounds)
            .filter { $0.duration >= least }
            .map { free in
                Opening(
                    interval: free,
                    workingParts: workingStretches.compactMap { $0.intersection(with: free) }
                        .filter { $0.duration >= least },
                    reach: reaches.first { $0.start <= free.start && free.end <= $0.end } ?? free,
                    endsTheDay: free.end >= plan.day.bounds.end,
                )
            }
    }

    /// A new break's length when no break length was used yet, in minutes.
    public static let newBreakMinutes = 30

    /// The working hours that apply to a block of `workspace`, which its
    /// note "Outside … hours" names: its own, or the day's hours from
    /// Settings, General, for a workspace without its own.
    public func hours(for workspace: Workspace?) -> WorkingHours {
        workspace?.workingHours ?? workingHours
    }

    /// Whether `workspace` is off at `moment`, or off all day, see
    /// ``TimeOffDay/isOffAllDay(_:during:)``. A block may still be planned
    /// then, and the form says so. A start of it asks first.
    public func isOff(_ workspace: Workspace, at moment: Date) -> Bool {
        timeOff.isOff(workspace.id, at: moment) || timeOff.isOffAllDay(workspace.id, during: workingHours)
    }

    /// Whether `interval`, a block of `workspace`, lies partly or wholly
    /// outside the working hours that apply to it on this day, see
    /// ``hours(for:)``. Its start and end each count as the minute they lie
    /// in, see ``Foundation/Date/startOfMinute``, as Today shows them, so a
    /// block shown ending at the hours' end is inside them, and one shown
    /// starting a minute before their start is outside. Nothing refuses it
    /// for that: Today only says so.
    public func isOutsideHours(_ interval: DateInterval, of workspace: Workspace?) -> Bool {
        let hours = hours(for: workspace).interval(on: plan.day, in: plan.day.calendar)
        return interval.start.startOfMinute < hours.start || interval.end.startOfMinute > hours.end
    }

    /// What the form opens with for `item`: a block of the first workspace
    /// ``offers(from:until:)`` gives at its start, or of the first active one
    /// when every one is off, with no project, no issue and the workspace's
    /// rhythm, or a break with no name when `item` asks for one or there is
    /// no workspace. An item inserted into a planned block, see
    /// ``NewPlanItem/blockWorkspaceID``, opens instead on the first active
    /// workspace other than the block's own, in the order of Settings, off,
    /// off all day or outside its hours alike, and on the block's own only
    /// when no other active one is left.
    /// Its length is the one drawn, else as
    /// ``defaultMinutes(isBreak:of:from:until:lastBreakMinutes:)`` says, with
    /// `lastBreakMinutes`, the last break length used, or `nil` for none.
    public func draft(for item: NewPlanItem, lastBreakMinutes: Int? = nil) -> PlanDraft {
        let choices = item.blockWorkspaceID == nil
            ? offers(from: item.start, until: item.end).map(\.workspace) + workspaces
            : workspaces
        let workspace = choices.first { $0.id != item.blockWorkspaceID } ?? choices.first
        let isBreak = item.isBreak || workspace == nil
        let minutes = item.minutes ?? defaultMinutes(
            isBreak: isBreak, of: workspace, from: item.start, until: item.end, lastBreakMinutes: lastBreakMinutes,
        )
        return PlanDraft(
            isBreak: isBreak, start: item.start, minutes: minutes,
            workspace: workspace, project: nil, issue: nil, rhythm: .workspaceDefault, name: "",
        )
    }

    /// The length a new item from `start` in free time that ends at `end`
    /// opens with when none was drawn, in minutes. A break's is
    /// `lastBreakMinutes`, the last break length used, or
    /// ``newBreakMinutes`` when there is none, cut to the free time. A
    /// block's is the default of `workspace`, cut to the free time and to
    /// its next time off, see ``offer(for:from:until:)``, or the app's
    /// default cut to the free time without a workspace.
    public func defaultMinutes(
        isBreak: Bool, of workspace: Workspace?, from start: Date, until end: Date, lastBreakMinutes: Int?,
    ) -> Int {
        let room = max(Int(end.timeIntervalSince(start) / 60), 0)
        if isBreak {
            return min(lastBreakMinutes ?? Self.newBreakMinutes, room)
        }
        return workspace.map { offer(for: $0, from: start, until: end).minutes }
            ?? min(WorkspaceRoster.defaultBlockMinutes, room)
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

    /// The summary of the working day, its target, planned and unplanned
    /// time only of the working time, see ``workingStretches``. The meetings
    /// and each workspace's row count all of the working day's hours, off
    /// or not, as they did before workspaces had hours of their own. Block
    /// time outside the working day's hours counts on its own line. See
    /// ``DayPlan/summary(of:leavingOut:)``.
    public func summary() throws -> DayPlan.Summary {
        try plan.summary(
            of: timeOff.workingDay(of: nil, during: workingHours),
            leavingOut: DayPlan.stretches(of: plan.day.bounds, outside: workingStretches),
        )
    }

    /// The blocks a new item from `start` in free time that ends at `end`
    /// offers, one per active workspace not off at `start` and not off all
    /// day, see ``TimeOffDay/isOffAllDay(_:during:)``, each as
    /// ``offer(for:from:until:)`` gives it, none of no length: first those
    /// whose hours hold `start`, then the others, each group in the
    /// workspaces' order.
    func offers(from start: Date, until end: Date) -> [BlockOffer] {
        let offers = workspaces.compactMap { workspace -> BlockOffer? in
            // Off all day is off for the whole day, also outside its own
            // hours, as a due block and a start read it.
            guard !timeOff.isOff(workspace.id, at: start), !timeOff.isOffAllDay(workspace.id, during: workingHours)
            else { return nil }
            let offer = offer(for: workspace, from: start, until: end)
            return offer.minutes > 0 ? offer : nil
        }
        func holdsStart(_ offer: BlockOffer) -> Bool {
            timeOff.workingDay(of: offer.workspace.id, during: workingHours).contains {
                $0.start <= start && start < $0.end
            }
        }
        return offers.filter(holdsStart) + offers.filter { !holdsStart($0) }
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
    /// "Yesterday".
    case yesterday
    /// "Today".
    case today
    /// "Tomorrow".
    case tomorrow
    /// Any other day, earlier or later, by its weekday's name, such as "Saturday".
    case weekday
}

public extension DayPlan {
    /// What Today calls the day that holds `day` at `now`, both read in
    /// `calendar`: yesterday, today, tomorrow, or any other day by its weekday.
    static func name(of day: Date, now: Date, in calendar: Calendar) -> PlanDayName {
        let today = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        if day < today.start {
            return day >= DayLog.day(before: now, calendar: calendar) ? .yesterday : .weekday
        }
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
