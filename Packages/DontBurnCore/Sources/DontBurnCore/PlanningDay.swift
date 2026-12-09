import Foundation
import SwiftData

/// One day as Today plans it: the plan around the meetings that count, the
/// day's time off, the working day, where a block can be added, and the
/// summary.
///
/// The working day is the hours of every active workspace, each moment once:
/// each one's own, or the day's hours given for one without, so with no own
/// hours anywhere it is the day's hours alone. A moment in it is working time
/// only while some active workspace whose hours hold it is not off. A time in
/// nobody's hours, or when everyone whose hours hold it is off, has no
/// opening and is not in the target.
///
/// A snapshot, like ``DayPlan``: read it again after a change. Time off he
/// worked anyway is left out, as it is off no longer, and so are the meetings
/// of a workspace that is off, as Today marks them "not counted". With no
/// calendar the day has no meetings and no Out of office, so the working day
/// is one gap and only a day off by hand is off.
public struct PlanningDay {
    /// A free stretch of the working day where a click adds a block.
    public struct Opening: Identifiable {
        /// From its start, ``DayPlan/now`` or later, to the next thing in the way.
        public let interval: DateInterval
        /// What a click offers: one block per workspace that is not off at
        /// its start. First those whose hours hold the start, then the
        /// others, each group in the workspaces' order.
        public let offers: [BlockOffer]

        /// Its end, which stays while ``DayPlan/now`` moves its start on.
        public var id: Date {
            interval.end
        }
    }

    /// The block a click on an opening adds for one workspace.
    public struct BlockOffer: Identifiable {
        /// The workspace, active and not off at ``start``.
        public let workspace: Workspace
        /// Where the block starts.
        public let start: Date
        /// Its length: the workspace's default, cut to the opening and to the
        /// workspace's next time off, never to the end of its hours.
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
    /// day's hours without ``everyoneOff``.
    public let workingStretches: [DateInterval]
    /// The stretches of the day when every active workspace is off, in
    /// order. None without an active workspace.
    public let everyoneOff: [DateInterval]
    /// The active workspaces, in their order.
    public let workspaces: [Workspace]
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
        let workspaces = try WorkspaceRoster(context: context).activeWorkspaces()
        // Each workspace's free time; what none of them has free is off for everyone.
        let free = workspaces.flatMap { DayPlan.stretches(of: day.bounds, outside: timeOff.offTimes(of: $0.id)) }
        self.plan = plan
        self.timeOff = timeOff
        self.workingHours = workingHours
        self.workspaces = workspaces
        workingStretches = timeOff.workingTime(during: workingHours)
        workingDay = plan.clipped(workingHours.span(of: timeOff.workingDay(of: nil, during: workingHours), on: day))
        everyoneOff = workspaces.isEmpty ? [] : DayPlan.stretches(of: day.bounds, outside: free)
    }

    /// Where a click adds a block: the plan's gaps in the working time, see
    /// ``workingStretches``, from ``DayPlan/now`` on, at least
    /// ``DayPlanner/step`` long, each with what it offers.
    public var openings: [Opening] {
        let least = TimeInterval(DayPlanner.step * 60)
        return workingStretches.flatMap(plan.gaps(in:))
            .filter { $0.duration >= least }
            .map { Opening(interval: $0, offers: offers(in: $0)) }
    }

    /// Whether the whole day is off, see ``TimeOffDay/isWholeDayOff(with:during:)``:
    /// "Day off" in place of "Planned 6:00 of 8:00".
    public var isDayOff: Bool {
        timeOff.isWholeDayOff(with: plan, during: workingHours)
    }

    /// The summary of the working day, its target, planned and unplanned
    /// time only of the working time, see ``workingStretches``. The meetings
    /// and each workspace's row count all of the working day's hours, off
    /// or not, as they did before workspaces had hours of their own. See
    /// ``DayPlan/summary(of:leavingOut:)``.
    public func summary() throws -> DayPlan.Summary {
        try plan.summary(
            of: timeOff.workingDay(of: nil, during: workingHours),
            leavingOut: DayPlan.stretches(of: plan.day.bounds, outside: workingStretches),
        )
    }

    /// The blocks a click on `opening` offers, one per active workspace not
    /// off at its start: first those whose hours hold the start, then the
    /// others, each group in the workspaces' order.
    func offers(in opening: DateInterval) -> [BlockOffer] {
        let start = Self.start(in: opening)
        let offers = workspaces.compactMap { workspace -> BlockOffer? in
            guard !timeOff.isOff(workspace.id, at: start) else { return nil }
            let off = timeOff.offTimes(of: workspace.id).first { $0.start > start }?.start
            let end = min(opening.end, off ?? opening.end)
            let minutes = min(workspace.defaultBlockMinutes, Int(end.timeIntervalSince(start) / 60))
            return minutes > 0 ? BlockOffer(workspace: workspace, start: start, minutes: minutes) : nil
        }
        func holdsStart(_ offer: BlockOffer) -> Bool {
            timeOff.workingDay(of: offer.workspace.id, during: workingHours).contains {
                $0.start <= start && start < $0.end
            }
        }
        return offers.filter(holdsStart) + offers.filter { !holdsStart($0) }
    }

    /// Where a block added to `opening` starts: its start moved on to the next
    /// quarter hour of the clock when that leaves a ``DayPlanner/step``,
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
