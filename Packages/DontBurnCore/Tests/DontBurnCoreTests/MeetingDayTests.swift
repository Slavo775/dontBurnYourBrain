@testable import DontBurnCore
import Foundation
import Testing

// Card #126: the busy stretches of a day, its free gaps between the working
// day's start and end, and until when the user is free at any moment.

// MARK: - The day's meetings

@Test func `the day's meetings are the counted ones of counted calendars, whole and by start`() {
    let review = calendarEvent("Acme design review", monday(10, 30), monday(11, 30), answer: .unanswered)
    let weekly = calendarEvent("Acme weekly", monday(9, 30), monday(10))
    let planning = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects, answer: .tentative)
    let declined = calendarEvent("Globex all hands", monday(13), monday(14), in: globexProjects, answer: .declined)
    let elsewhere = calendarEvent("Personal errand", monday(15), monday(16), in: "personal")

    #expect(meetingDay([review, declined, weekly, elsewhere, planning]).meetings == [weekly, planning, review])
}

@Test func `meetings of other days are left out, and so are those that end at its midnight or start at the next`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", local(12, 6, 10), local(12, 6, 11)),
        calendarEvent("Acme late call", local(12, 6, 23), monday(0)),
        calendarEvent("Globex early call", local(12, 8), local(12, 8, 1), in: globexProjects),
        calendarEvent("Globex planning", local(12, 8, 10), local(12, 8, 11), in: globexProjects),
    ])

    #expect(day.bounds == stretch(monday(0), local(12, 8)))
    #expect(day.meetings == [])
    #expect(day.busy == [])
}

// MARK: - Busy stretches

@Test func `overlapping meetings make one busy stretch, counted once`() {
    let day = meetingDay([
        calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
        calendarEvent("Acme design review", monday(10, 30), monday(11, 30)),
    ])

    #expect(day.meetings.count == 2)
    #expect(day.busy == [stretch(monday(10), monday(11, 30))])
    #expect(seconds(day.busy) == 90 * 60)
}

@Test func `meetings that only touch make one busy stretch, so no free gap lasts zero minutes`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", monday(9, 30), monday(10)),
        calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
    ])

    #expect(day.busy == [stretch(monday(9, 30), monday(11))])
    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [
        stretch(monday(9), monday(9, 30)), stretch(monday(11), monday(17)),
    ])
}

@Test func `a meeting inside another is absorbed by it`() {
    let workshop = calendarEvent("Acme workshop", monday(9), monday(12))
    let call = calendarEvent("Globex call", monday(10), monday(11), in: globexProjects)

    #expect(meetingDay([workshop, call]).busy == [stretch(monday(9), monday(12))])
    #expect(meetingDay([call, workshop]).busy == [stretch(monday(9), monday(12))])
}

@Test func `busy stretches come in order whatever order the events come in`() {
    let late = calendarEvent("Acme retro", monday(14), monday(15))
    let early = calendarEvent("Acme weekly", monday(9), monday(10))
    let noon = calendarEvent("Globex sync", monday(11), monday(12), in: globexProjects)
    let overlap = calendarEvent("Globex planning", monday(9, 30), monday(10, 30), in: globexProjects)

    for events in [[late, early, noon, overlap], [overlap, noon, early, late], [noon, late, overlap, early]] {
        let day = meetingDay(events)
        #expect(day.busy == [
            stretch(monday(9), monday(10, 30)), stretch(monday(11), monday(12)), stretch(monday(14), monday(15)),
        ])
        #expect(day.meetings == [early, overlap, noon, late])
    }
}

@Test func `an event that ends where it starts, or before it starts, makes nothing busy`() {
    let day = meetingDay([
        calendarEvent("Acme reminder", monday(10), monday(10)),
        calendarEvent("Globex typo", monday(12), monday(11), in: globexProjects),
    ])

    #expect(day.meetings == [])
    #expect(day.busy == [])
    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [stretch(monday(9), monday(17))])
}

@Test func `events that are no meetings, or in calendars that do not count, make nothing busy`() {
    let weekly = calendarEvent("Acme weekly", monday(9, 30), monday(10))
    let choices = CalendarChoices([
        CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace),
        CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: globexWorkspace),
    ])
    let day = meetingDay([
        weekly,
        calendarEvent("Acme all hands", monday(13), monday(14), answer: .declined),
        calendarEvent("Acme offsite", monday(0), local(12, 8), isAllDay: true),
        calendarEvent("Acme focus time", monday(15), monday(16), availability: .free, hasOtherAttendees: false),
        calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
        calendarEvent("Personal errand", monday(11), monday(12), in: "personal"),
    ], choices: choices)

    #expect(day.meetings == [weekly])
    #expect(day.busy == [stretch(monday(9, 30), monday(10))])
}

// MARK: - Free gaps

/// Acme weekly from 10 to 11 and Globex sync from 13 to 14.
private let twoMeetings = meetingDay([
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex sync", monday(13), monday(14), in: globexProjects),
])

@Test func `the free gaps of a working day from 9 to 17 lie between its meetings, in order`() {
    #expect(twoMeetings.freeGaps(from: monday(9), to: monday(17)) == [
        stretch(monday(9), monday(10)), stretch(monday(11), monday(13)), stretch(monday(14), monday(17)),
    ])
}

@Test func `a working day wider than the day is clipped to the day`() {
    #expect(twoMeetings.freeGaps(from: local(12, 6, 20), to: local(12, 8, 6)) == [
        stretch(monday(0), monday(10)), stretch(monday(11), monday(13)), stretch(monday(14), local(12, 8)),
    ])
}

@Test func `a working day that lies in another day has no free time in this one`() {
    #expect(twoMeetings.freeGaps(from: local(12, 8, 9), to: local(12, 8, 17)) == [])
    #expect(twoMeetings.freeGaps(from: local(12, 6, 9), to: local(12, 6, 17)) == [])
}

@Test func `a meeting at the working day's start or end leaves no zero-length gap`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", monday(9), monday(10)),
        calendarEvent("Globex wrap-up", monday(16), monday(17), in: globexProjects),
    ])

    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [stretch(monday(10), monday(16))])
}

@Test func `a meeting over the working day's start or end shortens the gap to its edge`() {
    let day = meetingDay([
        calendarEvent("Acme breakfast", monday(8, 30), monday(9, 30)),
        calendarEvent("Globex late sync", monday(16, 30), monday(17, 30), in: globexProjects),
    ])

    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [stretch(monday(9, 30), monday(16, 30))])
}

@Test func `meetings outside the working day leave it whole`() {
    let day = meetingDay([
        calendarEvent("Acme early call", monday(7), monday(8)),
        calendarEvent("Acme breakfast", monday(8), monday(9)),
        calendarEvent("Globex evening call", monday(17), monday(18), in: globexProjects),
    ])

    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [stretch(monday(9), monday(17))])
}

@Test func `a meeting over the whole working day leaves no free time`() {
    let day = meetingDay([calendarEvent("Acme workshop", monday(8), monday(18))])

    #expect(day.freeGaps(from: monday(9), to: monday(17)) == [])
}

@Test func `a working day that ends before it starts, or where it starts, has no free time`() {
    #expect(twoMeetings.freeGaps(from: monday(17), to: monday(9)) == [])
    #expect(twoMeetings.freeGaps(from: monday(12), to: monday(12)) == [])
    #expect(meetingDay([]).freeGaps(from: monday(17), to: monday(9)) == [])
}

// MARK: - Free until

@Test func `before a meeting the user is free until it starts`() {
    #expect(twoMeetings.freeUntil(monday(9), from: monday(9), to: monday(17)) == monday(10))
    #expect(twoMeetings.freeUntil(monday(9, 59), from: monday(9), to: monday(17)) == monday(10))
    #expect(twoMeetings.freeUntil(monday(12), from: monday(9), to: monday(17)) == monday(13))
}

@Test func `after the last meeting the user is free until the working day ends`() {
    #expect(twoMeetings.freeUntil(monday(14, 1), from: monday(9), to: monday(17)) == monday(17))
    #expect(twoMeetings.freeUntil(monday(16, 59), from: monday(9), to: monday(17)) == monday(17))
}

@Test func `at a meeting's start and inside it the user is not free`() {
    #expect(twoMeetings.freeUntil(monday(10), from: monday(9), to: monday(17)) == nil)
    #expect(twoMeetings.freeUntil(monday(10, 30), from: monday(9), to: monday(17)) == nil)
    #expect(twoMeetings.freeUntil(monday(11) - 1, from: monday(9), to: monday(17)) == nil)
}

@Test func `at a meeting's end the user is free again`() {
    #expect(twoMeetings.freeUntil(monday(11), from: monday(9), to: monday(17)) == monday(13))
    #expect(twoMeetings.freeUntil(monday(14), from: monday(9), to: monday(17)) == monday(17))
}

@Test func `between two meetings that touch the user is never free`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", monday(9, 30), monday(10)),
        calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
    ])

    #expect(day.freeUntil(monday(10), from: monday(9), to: monday(17)) == nil)
    #expect(day.freeUntil(monday(11), from: monday(9), to: monday(17)) == monday(17))
}

@Test func `outside the working day the user is not free, its end and before its start included`() {
    #expect(twoMeetings.freeUntil(monday(8, 59), from: monday(9), to: monday(17)) == nil)
    #expect(twoMeetings.freeUntil(monday(17), from: monday(9), to: monday(17)) == nil)
    #expect(twoMeetings.freeUntil(monday(20), from: monday(9), to: monday(17)) == nil)
    #expect(twoMeetings.freeUntil(local(12, 8, 9), from: monday(9), to: monday(17)) == nil)
}
