@testable import DontBurnCore
import Foundation
import Testing

// Card #126, the owner's answers at intake: which events count as meetings,
// which calendars count, and the workspace a meeting belongs to.

private let everyAnswer: [InvitationAnswer] = [.accepted, .tentative, .unanswered, .notAnInvitation, .declined]

// MARK: - Which events count

@Test(arguments: [InvitationAnswer.accepted, .tentative, .unanswered, .notAnInvitation])
func `an accepted, tentative, unanswered or uninvited event counts as a meeting`(answer: InvitationAnswer) {
    #expect(calendarEvent("Acme weekly", monday(9, 30), monday(10), answer: answer).countsAsMeeting)
}

@Test func `a declined event is no meeting, even when busy with others invited`() {
    #expect(!calendarEvent("Globex all hands", monday(13), monday(14), answer: .declined).countsAsMeeting)
    #expect(!calendarEvent(
        "Globex all hands", monday(13), monday(14), answer: .declined, availability: .free, hasOtherAttendees: false,
    ).countsAsMeeting)
}

@Test(arguments: everyAnswer)
func `an all-day event is no meeting, whatever the answer`(answer: InvitationAnswer) {
    #expect(!calendarEvent("Acme offsite", monday(0), local(12, 8), isAllDay: true, answer: answer).countsAsMeeting)
}

@Test(arguments: everyAnswer)
func `an event shown as free with nobody else invited is no meeting, whatever the answer`(answer: InvitationAnswer) {
    let focus = calendarEvent(
        "Acme focus time", monday(15), monday(16), answer: answer, availability: .free, hasOtherAttendees: false,
    )

    #expect(!focus.countsAsMeeting)
}

@Test func `an event shown as free with others invited counts, and so does a busy one with nobody else invited`() {
    #expect(calendarEvent("Globex planning", monday(10), monday(11), availability: .free).countsAsMeeting)
    #expect(calendarEvent("Acme design review", monday(10), monday(11), hasOtherAttendees: false).countsAsMeeting)
}

// MARK: - Which calendars count

@Test func `a calendar with no choice does not count and belongs to no workspace`() {
    for choices in [CalendarChoices([]), counting((globexProjects, globexWorkspace))] {
        #expect(!choices.counts(acmeTeam))
        #expect(choices.workspaceID(ofCalendar: acmeTeam) == nil)
    }
}

@Test func `a calendar chosen as not counted does not count and belongs to no workspace, even one it names`() {
    let choices = CalendarChoices([CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: acmeWorkspace)])

    #expect(!choices.counts(acmeTeam))
    #expect(choices.workspaceID(ofCalendar: acmeTeam) == nil)
}

@Test func `a counted calendar counts, in its workspace or in none`() {
    let choices = counting((acmeTeam, acmeWorkspace), (globexProjects, nil))

    #expect(choices.counts(acmeTeam))
    #expect(choices.workspaceID(ofCalendar: acmeTeam) == acmeWorkspace)
    #expect(choices.counts(globexProjects))
    #expect(choices.workspaceID(ofCalendar: globexProjects) == nil)
}

@Test func `when two choices name one calendar, the first one read wins`() {
    let counted = CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace)
    let notCounted = CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: nil)
    let inGlobex = CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: globexWorkspace)

    #expect(CalendarChoices([counted, notCounted]).counts(acmeTeam))
    #expect(CalendarChoices([counted, notCounted]).workspaceID(ofCalendar: acmeTeam) == acmeWorkspace)
    #expect(!CalendarChoices([notCounted, counted]).counts(acmeTeam))
    #expect(CalendarChoices([notCounted, counted]).workspaceID(ofCalendar: acmeTeam) == nil)
    #expect(CalendarChoices([inGlobex, counted]).workspaceID(ofCalendar: acmeTeam) == globexWorkspace)
}

// MARK: - A meeting's workspace

@Test func `a meeting belongs to its calendar's workspace, and to none when the calendar has none or does not count`() {
    let choices = CalendarChoices([
        CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace),
        CalendarChoice(calendarID: globexProjects, isCounted: true, workspaceID: nil),
        CalendarChoice(calendarID: "personal", isCounted: false, workspaceID: globexWorkspace),
    ])

    #expect(choices.workspaceID(of: calendarEvent("Acme weekly", monday(9), monday(10))) == acmeWorkspace)
    let planning = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects)
    #expect(choices.workspaceID(of: planning) == nil)
    #expect(choices.workspaceID(of: calendarEvent("Personal dentist", monday(12), monday(13), in: "personal")) == nil)
    #expect(choices.workspaceID(of: calendarEvent("Unknown", monday(14), monday(15), in: "unknown")) == nil)
}
