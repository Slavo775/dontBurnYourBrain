import Foundation

public extension CalendarEvent {
    /// The names an Out of office entry is known by, by default, since a
    /// Google calendar may send nothing else that marks one. "Nie som v
    /// práci" is there because an entry titled in Slovak comes with no
    /// marker either.
    static let outOfOfficeNames = ["Out of office", "OOO", "Nie som v práci"]

    /// Whether the event counts as a meeting, with ``outOfOfficeNames``.
    /// See ``countsAsMeeting(outOfOfficeNames:)``.
    var countsAsMeeting: Bool {
        countsAsMeeting(outOfOfficeNames: Self.outOfOfficeNames)
    }

    /// Whether the event counts as a meeting, an Out of office entry being
    /// known by `outOfOfficeNames`.
    ///
    /// Every event counts but four: one he declined, an all-day event, one
    /// whose time shows as free with nobody else invited, and an Out of
    /// office entry. A tentative answer, or none yet, still counts.
    func countsAsMeeting(outOfOfficeNames: [String]) -> Bool {
        answer != .declined && !isAllDay && !(availability == .free && !hasOtherAttendees)
            && !isOutOfOffice(names: outOfOfficeNames)
    }

    /// Whether the event is an Out of office entry: one he did not decline,
    /// whose time shows as unavailable, or whose title is one of `names` or
    /// starts with one, ignoring case and accents, so "Nie som v praci" is
    /// "Nie som v práci". A start must end where a word does,
    /// so "OOO: away" is one and "OOOps" is not. An all-day one is one too.
    /// An empty name matches nothing.
    ///
    /// One whose time shows as free never is, whatever its title, since a
    /// real Out of office entry is busy. So a colleague's "OOO" note in a
    /// shared calendar follows the meeting rules instead.
    func isOutOfOffice(names: [String] = outOfOfficeNames) -> Bool {
        guard answer != .declined, availability != .free else { return false }
        guard availability != .unavailable else { return true }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return names.contains { name in
            guard let found = title.range(of: name, options: [.anchored, .caseInsensitive, .diacriticInsensitive])
            else { return false }
            return title[found.upperBound...].first.map { !$0.isLetter && !$0.isNumber } ?? true
        }
    }

    /// The day the meeting form names before the event's time: the moment
    /// it starts, or `nil` when it starts on the day of `now` in `calendar`,
    /// where the day goes without saying. One that crosses midnight is named
    /// by the day it starts on.
    func shownDay(at now: Date, in calendar: Calendar) -> Date? {
        calendar.isDate(start, inSameDayAs: now) ? nil : start
    }
}

/// Which calendars count, the workspace each belongs to, and where its
/// meetings are logged, as the user's stored choices say.
///
/// A calendar with no choice, or one that is not counted, does not count.
/// When several choices name one calendar, the first one read wins, and so
/// does the first issue read for one month. Only a counted calendar with a
/// workspace logs its meetings to an issue, see ``meetingsMode(ofCalendar:)``.
public struct CalendarChoices: Hashable, Sendable {
    private let counted: Set<String>
    private let workspaces: [String: UUID]
    /// Where the meetings of each counted calendar with a workspace are logged.
    let meetings: [String: CalendarMeetings]

    /// The choices in `choices`, with the issues of `months`, as read from the local store.
    public init(_ choices: [CalendarChoice], months: [MeetingsMonth] = []) {
        let byCalendar = Dictionary(choices.map { ($0.calendarID, $0) }) { first, _ in first }
        let chosen = byCalendar.values.filter(\.isCounted)
        counted = Set(chosen.map(\.calendarID))
        workspaces = Dictionary(uniqueKeysWithValues: chosen.compactMap { choice in
            choice.workspaceID.map { (choice.calendarID, $0) }
        })
        var meetings: [String: CalendarMeetings] = [:]
        for choice in chosen where choice.workspaceID != nil {
            meetings[choice.calendarID] = CalendarMeetings(choice)
        }
        for row in months where !row.issueKey.isEmpty {
            let month = YearMonth(year: row.year, month: row.month)
            if meetings[row.calendarID]?.months[month] == nil {
                meetings[row.calendarID]?.months[month] = MeetingsIssue(projectID: row.projectID, key: row.issueKey)
            }
        }
        self.meetings = meetings
    }

    /// Whether the meetings of the calendar `calendarID` count.
    public func counts(_ calendarID: String) -> Bool {
        counted.contains(calendarID)
    }

    /// The identifier of the workspace the counted calendar `calendarID`
    /// belongs to, or `nil` when it belongs to none or does not count.
    public func workspaceID(ofCalendar calendarID: String) -> UUID? {
        workspaces[calendarID]
    }

    /// The identifier of the workspace `event` belongs to, through its
    /// calendar, or `nil` when it belongs to none.
    public func workspaceID(of event: CalendarEvent) -> UUID? {
        workspaceID(ofCalendar: event.calendarID)
    }

    /// The identifiers of the workspaces a counted calendar belongs to.
    public var workspaceIDs: Set<UUID> {
        Set(workspaces.values)
    }
}

/// One day's meetings, its Out of office entries, and where the day is busy
/// and free.
///
/// The day runs from midnight to midnight in the calendar given, so a day
/// when the clocks change lasts 23 or 25 hours. Only meetings of calendars
/// that count make it busy, and an Out of office entry never does. A meeting
/// that crosses midnight belongs to both days, clipped to each. With no
/// calendar, or none that counts, the whole day is free.
///
/// A meeting he marked "Not going", see ``MeetingSkips``, is no meeting
/// here: it is in ``skipped`` alone, so it is free time to every reader of
/// the day. It makes no busy stretch, is in no plan's way, holds no due
/// block, is never next, never "not tracked", never offered as an entry and
/// counts in no total.
public struct MeetingDay: Hashable, Sendable {
    /// The day, from its midnight to the next.
    public let bounds: DateInterval
    /// The meetings that count and lie at least partly inside the day, whole,
    /// by start. Those he is not going to are left out, see ``skipped``.
    public let meetings: [CalendarEvent]
    /// The meetings that would count but that ``skips`` skips, whole, by
    /// start: drawn faded on the day's timeline and in its list, and nowhere
    /// else.
    public let skipped: [CalendarEvent]
    /// The "Not going" marks the day was read with.
    public let skips: MeetingSkips
    /// The Out of office entries of calendars that count that lie at least
    /// partly inside the day, whole, by start. See ``TimeOffDay``.
    public let outOfOffice: [CalendarEvent]
    /// The times the meetings fill, clipped to the day, in order. Meetings
    /// that overlap or touch make one stretch, counted once.
    public let busy: [DateInterval]
    /// The choices the day was read with, which give each event's workspace.
    public let choices: CalendarChoices
    /// The calendar the day was read in.
    public let calendar: Calendar

    /// The day that holds `date` in `calendar`, its meetings and Out of
    /// office entries among `events` by `choices`, an Out of office entry
    /// being known by `outOfOfficeNames`, and the meetings `skips` skips
    /// set apart, see ``skipped``.
    public init(
        _ date: Date,
        in calendar: Calendar,
        events: [CalendarEvent],
        choices: CalendarChoices,
        outOfOfficeNames: [String] = CalendarEvent.outOfOfficeNames,
        skips: MeetingSkips = MeetingSkips(),
    ) {
        let bounds = Self.bounds(ofDayContaining: date, in: calendar)
        self.bounds = bounds
        self.choices = choices
        self.calendar = calendar
        self.skips = skips
        let inDay = events
            .filter { choices.counts($0.calendarID) }
            .filter { $0.start < bounds.end && $0.end > bounds.start && $0.start < $0.end }
            .sorted { $0.start < $1.start }
        let counting = inDay.filter { $0.countsAsMeeting(outOfOfficeNames: outOfOfficeNames) }
        meetings = counting.filter { !skips.skips($0) }
        skipped = counting.filter(skips.skips)
        outOfOffice = inDay.filter { $0.isOutOfOffice(names: outOfOfficeNames) }
        var busy: [DateInterval] = []
        for meeting in meetings {
            let start = max(meeting.start, bounds.start)
            let end = min(meeting.end, bounds.end)
            if let last = busy.last, start <= last.end {
                busy[busy.count - 1].end = max(last.end, end)
            } else {
                busy.append(DateInterval(start: start, end: end))
            }
        }
        self.busy = busy
    }

    /// The day that holds `date` in `calendar`, from its midnight to the next.
    /// Derived from `calendar`, so it lasts 23 or 25 hours when the clocks change.
    public static func bounds(ofDayContaining date: Date, in calendar: Calendar) -> DateInterval {
        if let day = calendar.dateInterval(of: .day, for: date) {
            return day
        }
        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start)
    }

    /// The free stretches of the working day from `start` to `end`, in order:
    /// the times no meeting fills. With no meeting, the whole working day.
    ///
    /// The working day is clipped to ``bounds``. One that ends before it
    /// starts has no free time.
    public func freeGaps(from start: Date, to end: Date) -> [DateInterval] {
        let end = min(end, bounds.end)
        var cursor = max(start, bounds.start)
        var gaps: [DateInterval] = []
        for stretch in busy where stretch.end > cursor {
            guard stretch.start < end else { break }
            if stretch.start > cursor {
                gaps.append(DateInterval(start: cursor, end: stretch.start))
            }
            cursor = stretch.end
        }
        if cursor < end {
            gaps.append(DateInterval(start: cursor, end: end))
        }
        return gaps
    }

    /// Until when the user is free at `moment`, in the working day from
    /// `start` to `end`: the next meeting's start, or the working day's end
    /// when no meeting comes first.
    ///
    /// `nil` when `moment` lies inside a meeting, or outside the working day.
    /// A meeting's start is busy and its end is free.
    public func freeUntil(_ moment: Date, from start: Date, to end: Date) -> Date? {
        freeGaps(from: start, to: end).first { $0.start <= moment && moment < $0.end }?.end
    }
}

public extension MeetingDay {
    /// The meetings and Out of office entries of the day that holds `day` in
    /// `calendar`: `today` or `later`, as the calendars last gave them, when
    /// it is theirs, otherwise none, as without a calendar.
    static func shown(on day: Date, today: MeetingDay?, later: MeetingDay?, in calendar: Calendar) -> MeetingDay {
        let bounds = bounds(ofDayContaining: day, in: calendar)
        return [today, later].compactMap(\.self).first { $0.bounds == bounds }
            ?? MeetingDay(day, in: calendar, events: [], choices: CalendarChoices([]))
    }

    /// How long the user is free at a moment, as "Nothing running" says it.
    enum FreeTime: Hashable, Sendable {
        /// Free until a meeting starts at this moment: "Free until 11:30".
        case until(Date)
        /// No meeting comes before midnight: "Free for the rest of the day".
        case restOfDay
    }

    /// How long the user is free at `moment`: until the next meeting's
    /// start, or for the rest of the day, to midnight.
    ///
    /// `nil` while a meeting is under way, or when `moment` lies outside the
    /// day. Meetings that overlap or touch make one stretch, so after two
    /// back to back he is free again only once both are over.
    func freeTime(at moment: Date) -> FreeTime? {
        guard let end = freeUntil(moment, from: bounds.start, to: bounds.end) else { return nil }
        return end < bounds.end ? .until(end) : .restOfDay
    }

    /// The first meeting that starts after `moment`, as the panel's footer
    /// names it, or `nil`. One under way at `moment`, or starting at it, is
    /// not next.
    func nextMeeting(after moment: Date) -> CalendarEvent? {
        meetings.first { $0.start > moment }
    }

    /// The meeting the compact panel's footer names in place of today's
    /// tracked time: the next one after `moment` while a block runs in
    /// `state`, working, paused or on a break. `nil` while none runs, or
    /// with no meeting ahead, and the footer shows the tracked time.
    func footerMeeting(at moment: Date, while state: TimerState) -> CalendarEvent? {
        state.hasBlock ? nextMeeting(after: moment) : nil
    }
}

/// What the compact panel's footer names in place of today's tracked time
/// while a block runs: the next meeting, or the planned block or break that
/// is due or next.
public enum FooterNext: Equatable {
    /// The next meeting: "Next: Acme weekly at 9:30".
    case meeting(CalendarEvent)
    /// The planned block offered, see ``DuePlan/offeredItem``, due at the
    /// moment when `isDue`, otherwise still ahead.
    case planned(TimeBlock, isDue: Bool)
    /// The planned break offered, see ``DuePlan/offeredItem``, due at the
    /// moment when `isDue`, otherwise still ahead.
    case plannedBreak(TimeBlock, isDue: Bool)

    /// What the footer names at `moment` while a block runs in `state`,
    /// working, paused or on a break: whichever comes first of the next
    /// meeting of `meetings`, see ``MeetingDay/footerMeeting(at:while:)``,
    /// and `planned`, the planned item offered. A meeting wins a tie, and a
    /// planned item that is due comes before any meeting ahead. `nil` while
    /// none runs, or with neither, and the footer shows the tracked time.
    public init?(at moment: Date, while state: TimerState, meetings: MeetingDay?, planned: PlannedItem?) {
        guard state.hasBlock else { return nil }
        let meeting = meetings?.footerMeeting(at: moment, while: state)
        if let planned, meeting.map({ $0.start > planned.plannedStart }) ?? true {
            switch planned {
            case let .block(block): self = .planned(block, isDue: block.isDue(at: moment))
            case let .plannedBreak(pause): self = .plannedBreak(pause, isDue: pause.isDue(at: moment))
            }
        } else if let meeting {
            self = .meeting(meeting)
        } else {
            return nil
        }
    }
}

public extension MeetingDay {
    /// The first meeting that starts inside a block from `start` lasting
    /// `minutes`, after its start and before its planned end, as the custom
    /// block form notes it, or `nil`.
    ///
    /// One under way at `start` is not one: he starts during it knowingly.
    /// Only this day's meetings count, so a block that runs past midnight is
    /// not checked beyond it.
    func meeting(startingInBlockFrom start: Date, minutes: Int) -> CalendarEvent? {
        guard let next = nextMeeting(after: start),
              next.start < start.addingTimeInterval(TimeInterval(max(0, minutes)) * 60)
        else { return nil }
        return next
    }
}
