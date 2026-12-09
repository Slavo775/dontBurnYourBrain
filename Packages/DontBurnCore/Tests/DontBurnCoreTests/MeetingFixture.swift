@testable import DontBurnCore
import Foundation

// Card #126: days of meetings read in ``prague``, on Monday 7 December 2026
// unless a test says otherwise. Every title is invented.

/// The sample Acme calendar's identifier.
let acmeTeam = "sample-acme-team"

/// The sample Globex calendar's identifier.
let globexProjects = "sample-globex-projects"

/// Both sample calendars' identifiers, for a reader asked about them both.
let bothCalendars: Set = [acmeTeam, globexProjects]

/// The workspace the Acme calendar belongs to in these tests.
let acmeWorkspace = UUID()

/// The workspace the Globex calendar belongs to in these tests.
let globexWorkspace = UUID()

/// Both sample calendars counted, each in its own workspace.
let bothCounted = counting((acmeTeam, acmeWorkspace), (globexProjects, globexWorkspace))

/// The choices that count each calendar named, in the workspace paired with it.
func counting(_ calendars: (String, UUID?)...) -> CalendarChoices {
    CalendarChoices(calendars.map { CalendarChoice(calendarID: $0.0, isCounted: true, workspaceID: $0.1) })
}

/// Monday 7 December 2026 at `hour`:`minute` on Prague's clock, a day of 24 hours.
func monday(_ hour: Int, _ minute: Int = 0) -> Date {
    local(12, 7, hour, minute)
}

/// The time from `start` to `end`.
func stretch(_ start: Date, _ end: Date) -> DateInterval {
    DateInterval(start: start, end: end)
}

/// The seconds `stretches` last in all.
func seconds(_ stretches: [DateInterval]) -> TimeInterval {
    stretches.reduce(0) { $0 + $1.duration }
}

/// An event whose id and title are `title`, in `calendarID`, from `start` to
/// `end`: busy, accepted and with others invited unless said otherwise.
func calendarEvent(
    _ title: String, _ start: Date, _ end: Date, in calendarID: String = acmeTeam,
    isAllDay: Bool = false, answer: InvitationAnswer = .accepted,
    availability: EventAvailability = .busy, hasOtherAttendees: Bool = true,
) -> CalendarEvent {
    CalendarEvent(
        id: title, calendarID: calendarID, title: title, start: start, end: end, isAllDay: isAllDay,
        answer: answer, availability: availability, hasOtherAttendees: hasOtherAttendees,
    )
}

/// The day that holds `date` in Prague, Monday unless said otherwise, with
/// `events` counted by `choices`.
func meetingDay(
    _ events: [CalendarEvent], on date: Date = monday(12), choices: CalendarChoices = bothCounted,
) -> MeetingDay {
    MeetingDay(date, in: prague, events: events, choices: choices)
}
