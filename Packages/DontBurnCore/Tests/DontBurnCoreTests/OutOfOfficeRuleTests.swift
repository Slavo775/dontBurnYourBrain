@testable import DontBurnCore
import Foundation
import Testing

// Card #130: which calendar event is an Out of office entry, and that one is
// never a meeting. Monday 7 December 2026 in Prague. Every title is invented.
// Card #232: "Nie som v práci", Slovak for "I am not at work", is a default
// name too, and every name matches ignoring accents as well as case.

private let everyAnswer: [InvitationAnswer] = [.accepted, .tentative, .unanswered, .notAnInvitation]

/// An event titled `title` on Monday from 13:00 to 15:00 in the Acme calendar.
private func titled(_ title: String, availability: EventAvailability = .busy) -> CalendarEvent {
    calendarEvent(title, monday(13), monday(15), availability: availability)
}

// MARK: - Recognising an entry

@Test(arguments: everyAnswer)
func `an event whose time shows as unavailable is Out of office, whatever its title or answer`(
    answer: InvitationAnswer,
) {
    let away = calendarEvent("Acme design review", monday(13), monday(15), answer: answer, availability: .unavailable)

    #expect(away.isOutOfOffice())
    #expect(away.isOutOfOffice(names: []))
    #expect(!away.countsAsMeeting)
}

@Test(arguments: [
    "Out of office", "out of office", "OUT OF OFFICE", "OOO", "ooo", "Ooo", "  OOO  ", "OOO: away",
    "OOO - Acme", "Out of office (Globex)", "OOO 2 days", "Out of office.", "OOO\naway",
    "Nie som v práci", "nie som v praci", "Nie som v práci - lekár", "NIE SOM V PRÁCI: Globex",
    "Nie som v pra\u{0301}ci - lekár", "Öut of office",
])
func `a title that is or starts with a default name, ignoring case and accents, makes an Out of office entry`(
    title: String,
) {
    #expect(titled(title).isOutOfOffice())
    #expect(!titled(title).countsAsMeeting)
}

@Test(arguments: [
    "OOOps", "Ooops", "OOO2", "Out of officers", "Out of offices", "Out of", "OO", "Not OOO",
    "Acme OOO sync", "Back from out of office", "", "   ",
    "Nie som v prácikde", "Nie som v pra\u{0301}cia", "Nie som", "Acme: nie som v práci",
])
func `a title that only holds a name, or runs on past it in the same word, is no Out of office entry`(title: String) {
    #expect(!titled(title).isOutOfOffice())
    #expect(titled(title).countsAsMeeting)
}

@Test func `an all-day Out of office entry counts, by its title or its availability`() {
    let byTitle = calendarEvent("OOO", monday(0), local(12, 7, 23, 59), isAllDay: true)
    let byAvailability = calendarEvent(
        "Acme offsite", monday(0), local(12, 8), isAllDay: true, availability: .unavailable,
    )

    #expect(byTitle.isOutOfOffice())
    #expect(byAvailability.isOutOfOffice())
    #expect(!calendarEvent("Acme offsite", monday(0), local(12, 8), isAllDay: true).isOutOfOffice())
}

@Test func `a declined Out of office entry is none, by title or by availability`() {
    for title in ["OOO", "Nie som v práci"] {
        for availability in [EventAvailability.busy, .unavailable, .free] {
            let declined = calendarEvent(title, monday(13), monday(15), answer: .declined, availability: availability)
            #expect(!declined.isOutOfOffice())
            #expect(!declined.countsAsMeeting)
        }
    }
}

@Test func `an empty name matches nothing, and the names passed in replace the default ones`() {
    #expect(!titled("Acme weekly").isOutOfOffice(names: [""]))
    #expect(!titled("").isOutOfOffice(names: [""]))
    #expect(!titled("OOO").isOutOfOffice(names: []))
    #expect(titled("OOO").countsAsMeeting(outOfOfficeNames: []))
    #expect(titled("Vacation week").isOutOfOffice(names: ["Vacation"]))
    #expect(!titled("Vacation week").countsAsMeeting(outOfOfficeNames: ["Vacation"]))
    #expect(!titled("Out of office").isOutOfOffice(names: ["Vacation"]))
    #expect(CalendarEvent.outOfOfficeNames == ["Out of office", "OOO", "Nie som v práci"])
}

@Test(arguments: [false, true])
func `an entry shown as free is never Out of office, whatever its title, and follows the meeting rules`(
    hasOthers: Bool,
) {
    for title in ["OOO", "Out of office", "OOO: away", "Nie som v práci", "nie som v praci"] {
        let free = calendarEvent(title, monday(13), monday(15), availability: .free, hasOtherAttendees: hasOthers)
        #expect(!free.isOutOfOffice())
        #expect(!free.isOutOfOffice(names: [title]))
        // Free with others invited is a meeting; free with nobody else is not.
        #expect(free.countsAsMeeting == hasOthers)
    }
    let allDay = calendarEvent(
        "OOO", monday(0), local(12, 8), isAllDay: true, availability: .free, hasOtherAttendees: hasOthers,
    )
    #expect(!allDay.isOutOfOffice())
    #expect(!allDay.countsAsMeeting)
}

@Test(arguments: [EventAvailability.busy, .unavailable])
func `an OOO entry shown as busy or unavailable is still Out of office, alone or with others`(
    availability: EventAvailability,
) {
    for hasOthers in [false, true] {
        let away = calendarEvent(
            "OOO", monday(13), monday(15), availability: availability, hasOtherAttendees: hasOthers,
        )
        #expect(away.isOutOfOffice())
        #expect(!away.countsAsMeeting)
    }
}

// MARK: - Never a meeting, never busy

@Test func `an Out of office entry leaves the meetings, the busy stretches and free until, and is listed apart`() {
    let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
    let away = calendarEvent("OOO: dentist", monday(12), monday(14))
    let unavailable = calendarEvent(
        "Globex offsite prep", monday(15), monday(16), in: globexProjects, availability: .unavailable,
    )
    let allDay = calendarEvent("Out of office", monday(0), local(12, 8), isAllDay: true)
    let day = meetingDay([unavailable, away, allDay, weekly])

    #expect(day.meetings == [weekly])
    #expect(day.outOfOffice == [allDay, away, unavailable])
    #expect(day.busy == [stretch(monday(10), monday(11))])
    #expect(day.freeUntil(monday(11), from: day.bounds.start, to: day.bounds.end) == day.bounds.end)
    #expect(day.freeUntil(monday(12), from: day.bounds.start, to: day.bounds.end) == day.bounds.end)
    let gaps = day.freeGaps(from: monday(9), to: monday(17))
    #expect(gaps == [stretch(monday(9), monday(10)), stretch(monday(11), monday(17))])
}

@Test func `a Nie som v práci entry is listed apart, never a meeting or busy, and only from a calendar that counts`() {
    let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
    let away = calendarEvent("Nie som v praci - lekár", monday(12), monday(14))
    let day = meetingDay([away, weekly])

    #expect(day.meetings == [weekly])
    #expect(day.outOfOffice == [away])
    #expect(day.busy == [stretch(monday(10), monday(11))])
    #expect(meetingDay([away], choices: CalendarChoices([])).outOfOffice == [])
    #expect(meetingDay([away], choices: CalendarChoices([])).busy == [])
}

@Test func `an Out of office entry of a calendar that does not count, or that he declined, is not listed`() {
    let away = calendarEvent("OOO", monday(12), monday(14))
    let declined = calendarEvent("Out of office", monday(12), monday(14), in: globexProjects, answer: .declined)

    #expect(meetingDay([away], choices: counting((globexProjects, globexWorkspace))).outOfOffice == [])
    #expect(meetingDay([away], choices: CalendarChoices([])).outOfOffice == [])
    #expect(meetingDay([declined]).outOfOffice == [])
    #expect(meetingDay([declined]).meetings == [])
}

@Test func `an Out of office entry of another day, or with no length, is not listed`() {
    let tuesday = calendarEvent("OOO", local(12, 8, 9), local(12, 8, 17))
    let empty = calendarEvent("OOO", monday(12), monday(12))

    #expect(meetingDay([tuesday, empty]).outOfOffice == [])
    #expect(meetingDay([tuesday], on: local(12, 8, 12)).outOfOffice == [tuesday])
}

@Test func `the day reads Out of office by the names passed in, and by availability whatever they are`() {
    let byTitle = calendarEvent("OOO", monday(12), monday(14))
    let unavailable = calendarEvent("Acme review", monday(15), monday(16), availability: .unavailable)
    let none = MeetingDay(
        monday(12), in: prague, events: [byTitle, unavailable], choices: bothCounted, outOfOfficeNames: [],
    )

    #expect(none.meetings == [byTitle])
    #expect(none.outOfOffice == [unavailable])
    #expect(none.busy == [stretch(monday(12), monday(14))])
}

@Test func `the day keeps the choices and the calendar it was read with, and the workspaces of counted calendars`() {
    let choices = counting((acmeTeam, acmeWorkspace), (globexProjects, nil), ("personal", acmeWorkspace))
    let day = meetingDay([], choices: choices)

    #expect(day.choices == choices)
    #expect(day.calendar == prague)
    #expect(choices.workspaceIDs == [acmeWorkspace])
    #expect(bothCounted.workspaceIDs == [acmeWorkspace, globexWorkspace])
    #expect(CalendarChoices([]).workspaceIDs == [])
    let notCounted = CalendarChoices([
        CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: acmeWorkspace),
    ])
    #expect(notCounted.workspaceIDs == [])
}
