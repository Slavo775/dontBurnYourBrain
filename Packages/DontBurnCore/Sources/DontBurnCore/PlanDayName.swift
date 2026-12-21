import Foundation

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
