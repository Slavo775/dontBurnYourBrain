import Foundation
import SwiftData

/// The meetings Proposed offers to add, in its group "Meetings": each one of
/// the last ``AgentTimeLog/keepingDays`` days that the day view offers "Add
/// as meeting", see ``MeetingOffers``, and that he did not dismiss there.
///
/// So each counts, by its calendar and by ``TimeOffDay/counts(_:)``, where
/// time off he worked anyway counts, is over, has time that is not tracked,
/// carries no entry and is not marked "Not going". One with no key never
/// counts, see ``TimerEngine/isTaken(_:)``. A meeting is listed once, on the
/// day it starts, and only when that day lies in the window, see
/// ``window(at:calendar:)``, so one across midnight is not listed twice.
/// With no calendar, or none that counts, there is none. Accept adds one
/// through the form "Add as meeting", exactly as the day view does, and
/// nothing is added without it.
public struct ProposedMeetings {
    /// One meeting offered.
    public struct Meeting: Identifiable {
        /// What the meeting offers: "Add as meeting", in its one workspace or
        /// with a menu of ``MeetingOffer/choices``.
        public let offer: MeetingOffer
        /// Midnight at the start of the day it is listed on, the day it starts.
        public let day: Date
        /// The issue the form "Add as meeting" opens with, see
        /// ``TimerEngine/preselectedIssue(for:in:calendarIssue:isShown:at:)``,
        /// or `nil` for none: with no workspace yet, with no tracker that keeps
        /// time and no calendar issue, or while the meeting's month still
        /// needs its issue, which the new-month prompt asks for first.
        public let issue: MeetingsLink?

        /// The meeting's ``CalendarEvent/key``, which a dismissal keeps.
        public var id: String {
            offer.meeting.key
        }
    }

    /// One day's meetings, by start.
    public struct Day: Identifiable {
        /// Midnight at the start of the day.
        public let day: Date
        /// Its meetings.
        public let meetings: [Meeting]

        /// The day.
        public var id: Date {
            day
        }
    }

    /// The days with meetings offered, newest first.
    public let days: [Day]

    /// Every meeting offered, in order: what the sidebar counts.
    public var meetings: [Meeting] {
        days.flatMap(\.meetings)
    }

    /// The meetings of `days` offered at `now`, read from `context`, without
    /// those `log` holds as dismissed, see ``AgentTimeLog/dismissedMeetings``.
    /// A day outside the window at `now` in `calendar` is left out.
    /// Each issue is the one the form opens with: the calendar's, as
    /// `choices` name it now, such as ``CalendarConnection/choices``, rather
    /// than as the days were read, and `keepsTime` tells whether an account's
    /// tracker keeps time, as its adapter's ``TrackerCapability/keepTime`` says.
    public init(
        _ days: [MeetingDay], choices: CalendarChoices, log: AgentTimeLog, in context: ModelContext, now: Date,
        calendar: Calendar, keepsTime: (TrackerAccount) -> Bool,
    ) throws {
        let window = Self.window(at: now, calendar: calendar)
        let engine = TimerEngine(context: context)
        var listed: Set<String> = []
        var found: [Day] = []
        for day in days where window.start <= day.bounds.start && day.bounds.start < window.end {
            // A meeting he worked anyway during counts, as in the day view.
            let timeOff = try TimeOffDay(day, in: context).withoutWorkedAnyway
            var meetings: [Meeting] = []
            for offer in try MeetingOffers(timeOff, in: context, now: now).offers where offer.step == .add {
                let meeting = offer.meeting
                guard day.bounds.start <= meeting.start, meeting.start < day.bounds.end,
                      log.dismissedMeetings[meeting.key] == nil, listed.insert(meeting.key).inserted
                else { continue }
                try meetings.append(Meeting(
                    offer: offer, day: day.bounds.start,
                    issue: engine.preselectedIssue(
                        for: offer, choices: choices, calendar: calendar, keepsTime: keepsTime, at: now,
                    ),
                ))
            }
            if !meetings.isEmpty {
                found.append(Day(day: day.bounds.start, meetings: meetings))
            }
        }
        self.days = found.sorted { $0.day > $1.day }
    }

    /// The days Proposed lists at `now` in `calendar`: from the midnight that
    /// starts the oldest of the ``AgentTimeLog/keepingDays`` days, the 13
    /// before today, to the midnight that ends today. What the meetings are
    /// read for.
    public static func window(at now: Date, calendar: Calendar) -> DateInterval {
        let oldest = ProposedTime.oldestDay(now: now, calendar: calendar)
        return DateInterval(start: oldest, end: max(oldest, MeetingDay.bounds(ofDayContaining: now, in: calendar).end))
    }

    /// When the group may change by itself after `now`, the moment one of
    /// the meetings of `days` ends, or `nil` with none ahead, since only a
    /// change to the store or the calendars, or a new day, changes it then.
    public static func nextRedraw(of days: [MeetingDay], after now: Date) -> Date? {
        days.lazy.flatMap(\.meetings).map(\.end).filter { $0 > now }.min()
    }
}

extension TimerEngine {
    /// The issue the form "Add as meeting" opens with for `offer`, at `now`,
    /// as ``preselectedIssue(for:in:calendarIssue:isShown:at:)`` reads it in
    /// its one workspace, with the issue its calendar names for its month by
    /// `choices` in `calendar`, see ``CalendarChoices/step(logging:in:calendar:)``.
    /// `nil` while the month still needs its issue, since the new-month
    /// prompt asks first. The Issue row shows while a project of the
    /// workspace has a tracker that keeps time, as `keepsTime` says.
    func preselectedIssue(
        for offer: MeetingOffer, choices: CalendarChoices, calendar: Calendar, keepsTime: (TrackerAccount) -> Bool,
        at now: Date,
    ) throws -> MeetingsLink? {
        let workspaceID = offer.workspace?.id
        guard case let .log(calendarIssue) = choices.step(logging: offer.meeting, in: workspaceID, calendar: calendar)
        else { return nil }
        let isShown = offer.workspace.map { TimeReview.isOffered(for: $0, keepsTime: keepsTime) } ?? false
        return try preselectedIssue(
            for: offer.meeting, in: workspaceID, calendarIssue: calendarIssue, isShown: isShown, at: now,
        )
    }
}
