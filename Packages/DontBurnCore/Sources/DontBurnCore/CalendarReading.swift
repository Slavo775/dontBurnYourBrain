import Foundation

// The calendar as the shared package sees it: plain values and one protocol,
// with no EventKit. The Mac's adapter maps EventKit's events to these values.
// A meeting's title belongs to the user and his employers: it is shown, never
// logged, and never stored beyond what a card names.

/// The user's answer to an invitation.
public enum InvitationAnswer: Hashable, Sendable {
    /// He accepted.
    case accepted
    /// He answered maybe.
    case tentative
    /// He declined.
    case declined
    /// He was invited and has not answered yet.
    case unanswered
    /// The event is no invitation to him, such as one he made himself.
    case notAnInvitation
}

/// Whether an event shows its time as busy or free, as the calendar marks it.
public enum EventAvailability: Hashable, Sendable {
    /// The time shows as busy, the default of a calendar event.
    case busy
    /// The time shows as free.
    case free
    /// The time shows as unavailable, as an Out of office entry may mark it.
    case unavailable
}

/// A calendar's color, as red, green and blue from 0 to 1 in sRGB.
public struct CalendarColor: Hashable, Sendable {
    /// The red part, from 0 to 1.
    public let red: Double
    /// The green part, from 0 to 1.
    public let green: Double
    /// The blue part, from 0 to 1.
    public let blue: Double

    /// The color of `red`, `green` and `blue`, each from 0 to 1.
    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// One calendar on the Mac, as a plain value.
public struct EventCalendar: Hashable, Sendable {
    /// The calendar's identifier on this Mac. It differs on another Mac, so
    /// only the local store keeps it.
    public let id: String
    /// The calendar's name.
    public let title: String
    /// The name of the account the calendar belongs to, such as a Google
    /// account or "On My Mac", so the calendars can be grouped by it.
    public let account: String
    /// The calendar's color, for the dot Settings shows, or `nil` for none.
    public let color: CalendarColor?

    /// The calendar `id`, named `title`, in `account`, drawn in `color`.
    public init(id: String, title: String, account: String, color: CalendarColor? = nil) {
        self.id = id
        self.title = title
        self.account = account
        self.color = color
    }
}

/// One event of a calendar, as a plain value: a meeting or anything else in it.
///
/// It names no attendee. Whether anyone else is invited is all the rules need.
public struct CalendarEvent: Hashable, Sendable {
    /// The event's identifier. Occurrences of a repeating event can share it,
    /// so with ``start`` it names one occurrence.
    public let id: String
    /// The occurrence's identity, which stays when the event moves, on this
    /// Mac and on others: for EventKit, the server's identifier, with the
    /// original start of one occurrence of a repeating event. An entry made
    /// from the meeting keeps it, see ``TimeEntry/calendarEventKey``.
    public let key: String
    /// The identity every occurrence of a repeating event shares, which
    /// "Not going to any" marks: for EventKit, the server's identifier, the
    /// one ``key`` starts with. `nil` for an event that does not repeat.
    public let seriesKey: String?
    /// The ``EventCalendar/id`` of the calendar the event is in.
    public let calendarID: String
    /// The event's title. Shown, never logged.
    public let title: String
    /// When it starts.
    public let start: Date
    /// When it ends.
    public let end: Date
    /// Whether it lasts whole days rather than hours.
    public let isAllDay: Bool
    /// The user's answer to the invitation.
    public let answer: InvitationAnswer
    /// Whether its time shows as busy or free.
    public let availability: EventAvailability
    /// Whether anyone besides the user is invited.
    public let hasOtherAttendees: Bool

    /// The event `id` in the calendar `calendarID`, from `start` to `end`,
    /// whose ``key`` is `key`, or `id` without one, and which repeats as
    /// `seriesKey` names, or does not with `nil`.
    public init(
        id: String,
        key: String? = nil,
        seriesKey: String? = nil,
        calendarID: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        answer: InvitationAnswer = .accepted,
        availability: EventAvailability = .busy,
        hasOtherAttendees: Bool = true,
    ) {
        self.id = id
        self.key = key ?? id
        self.seriesKey = seriesKey
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.answer = answer
        self.availability = availability
        self.hasOtherAttendees = hasOtherAttendees
    }
}

/// The calendars the Mac keeps, read through an adapter such as EventKit's.
///
/// When the calendar is not set up or not permitted, the adapter lists no
/// calendar and no event, so the whole day reads as free.
public protocol CalendarReading: Sendable {
    /// Every calendar the adapter can read.
    func calendars() async throws -> [EventCalendar]

    /// Every event of the calendars whose ``EventCalendar/id`` is in
    /// `calendarIDs` that lies at least partly inside `interval`, such as one
    /// day from ``MeetingDay/bounds(ofDayContaining:in:)``. An event that
    /// crosses its start or end is listed whole.
    ///
    /// With no identifier, or none the adapter finds, it lists no event and
    /// reads none, so a calendar that does not count is never read.
    func events(touching interval: DateInterval, in calendarIDs: Set<String>) async throws -> [CalendarEvent]

    /// A new stream that yields each time a calendar or an event changed, so
    /// the reader lists them again. It ends when the task that reads it is
    /// cancelled.
    func changes() -> AsyncStream<Void>

    /// Asks the calendars' accounts to fetch from their servers, when the
    /// adapter can and the system finds it needed. What it fetches arrives
    /// through ``changes()``. It never says whether a fetch happened.
    func refetch() async
}

public extension CalendarReading {
    /// Fetches nothing: a reader kept in memory has no server to ask.
    func refetch() async {}
}
