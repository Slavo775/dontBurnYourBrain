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

    /// The calendar `id`, named `title`, in `account`.
    public init(id: String, title: String, account: String) {
        self.id = id
        self.title = title
        self.account = account
    }
}

/// One event of a calendar, as a plain value: a meeting or anything else in it.
///
/// It names no attendee. Whether anyone else is invited is all the rules need.
public struct CalendarEvent: Hashable, Sendable {
    /// The event's identifier. Occurrences of a repeating event can share it,
    /// so with ``start`` it names one occurrence.
    public let id: String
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

    /// The event `id` in the calendar `calendarID`, from `start` to `end`.
    public init(
        id: String,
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

    /// Every event, in any calendar, that lies at least partly inside
    /// `interval`, such as one day from ``MeetingDay/bounds(ofDayContaining:in:)``.
    /// An event that crosses its start or end is listed whole.
    func events(touching interval: DateInterval) async throws -> [CalendarEvent]

    /// A new stream that yields each time a calendar or an event changed, so
    /// the reader lists them again. It ends when its reader stops.
    func changes() -> AsyncStream<Void>
}
