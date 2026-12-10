import Foundation

/// The day Today shows: today, a later day it plans, or an earlier day with
/// what happened, as its day buttons and their keys chose. A later day that
/// the clock reaches shows as today. An earlier day stays the day it is.
public struct ShownDay: Equatable, Sendable {
    /// A press of one of Today's day buttons, or of its keys.
    public enum Intent: Sendable {
        /// "Plan tomorrow" or "Plan Monday", ⇧⌘→: the next weekday after
        /// today, see ``DayPlan/nextWeekday(after:in:)``. Only while today
        /// shows, as the button does.
        case planNextWeekday
        /// ‹, ⌘←: the day before the shown one.
        case previousDay
        /// ›, ⌘→: the day after the shown one.
        case nextDay
        /// "Back to today", ⌘T: today again.
        case today

        /// What ⌘→ asks, with ⇧ or without, whichever day button's shortcut
        /// took the key: ⇧⌘→ the next weekday, ⌘→ the day after the shown one.
        public init(rightArrowWithShift shift: Bool) {
            self = shift ? .planNextWeekday : .nextDay
        }
    }

    /// Where the shown day lies against today.
    public enum Kind: Equatable, Sendable {
        /// An earlier day: what happened, with its plan read only.
        case past
        /// Today, which Today plans and tracks.
        case today
        /// A later day, which Today plans.
        case later
    }

    /// The day chosen.
    private enum Choice: Equatable, Sendable {
        case today
        /// A later day, from its midnight, which shows as today once the clock reaches it.
        case later(Date)
        /// An earlier day, from its midnight.
        case earlier(Date)
    }

    private var choice = Choice.today

    /// Today.
    public init() {}

    /// The day that holds `day`, as it shows at `now`, both read in `calendar`.
    public init(showing day: Date, at now: Date, in calendar: Calendar) {
        choice = Self.choice(of: day, at: now, in: calendar)
    }

    /// The later day shown at `now`, from its midnight, or `nil` while today
    /// or an earlier day shows. Both are read in `calendar`.
    public func laterDay(at now: Date, in calendar: Calendar) -> Date? {
        otherDay(at: now, in: calendar).flatMap { $0 > now ? $0 : nil }
    }

    /// The day shown at `now`: the other day, from its midnight, or `now`
    /// itself while today shows.
    public func day(at now: Date, in calendar: Calendar) -> Date {
        otherDay(at: now, in: calendar) ?? now
    }

    /// Where the day shown at `now` lies against today, read in `calendar`.
    public func kind(at now: Date, in calendar: Calendar) -> Kind {
        otherDay(at: now, in: calendar).map { $0 < now ? .past : .later } ?? .today
    }

    /// Whether the day shown at `now` can be planned: today or a later day.
    /// An earlier day's plan is read only.
    public func canPlan(at now: Date, in calendar: Calendar) -> Bool {
        kind(at: now, in: calendar) != .past
    }

    /// The day `intent` goes to at `now`, such as for its VoiceOver name, or
    /// `nil` when it does nothing: ``Intent/planNextWeekday`` while another
    /// day than today shows. Both are read in `calendar`.
    public func target(of intent: Intent, at now: Date, in calendar: Calendar) -> Date? {
        let shown = MeetingDay.bounds(ofDayContaining: day(at: now, in: calendar), in: calendar)
        switch intent {
        case .planNextWeekday:
            return kind(at: now, in: calendar) == .today ? DayPlan.nextWeekday(after: now, in: calendar) : nil
        case .previousDay:
            return DayLog.day(before: shown.start, calendar: calendar)
        case .nextDay:
            return shown.end
        case .today:
            return now
        }
    }

    /// Takes `intent` at `now`, the days read in `calendar`, and returns
    /// whether it took it. ``Intent/planNextWeekday`` does nothing while
    /// another day than today shows.
    @discardableResult
    public mutating func press(_ intent: Intent, at now: Date, in calendar: Calendar) -> Bool {
        guard let target = target(of: intent, at: now, in: calendar) else { return false }
        choice = Self.choice(of: target, at: now, in: calendar)
        return true
    }

    /// The other day shown at `now`, from its midnight, or `nil` while today shows.
    private func otherDay(at now: Date, in calendar: Calendar) -> Date? {
        let today = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        switch choice {
        case .today:
            return nil
        case let .later(day):
            return day >= today.end ? day : nil
        case let .earlier(day):
            return day < today.start || day >= today.end ? day : nil
        }
    }

    /// What shows the day that holds `day` at `now`: today, or the other day from its midnight.
    private static func choice(of day: Date, at now: Date, in calendar: Calendar) -> Choice {
        let today = MeetingDay.bounds(ofDayContaining: now, in: calendar)
        let start = MeetingDay.bounds(ofDayContaining: day, in: calendar).start
        if start < today.start {
            return .earlier(start)
        }
        return start >= today.end ? .later(start) : .today
    }
}
