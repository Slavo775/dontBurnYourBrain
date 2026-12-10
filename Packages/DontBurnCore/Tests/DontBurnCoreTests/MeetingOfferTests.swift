@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #176: what a meeting offers on any day, read at Monday 7 December
// 2026 at noon in Prague unless a test says otherwise: "Add as meeting" once
// it is over and not taken, "Count for" before it starts, and "Remove from
// tracked time" once it was added or counted. Every title is invented.

/// Monday at noon, when the offers are read unless a test says otherwise.
private let noon = monday(12)

/// The Acme calendar with no workspace, and the Globex one in Globex.
private func acmeWithNoWorkspace(_ desk: Desk) -> CalendarChoices {
    counting((acmeTeam, nil), (globexProjects, desk.globex.id))
}

extension Desk {
    /// What each meeting of `events` on the Prague day that holds `date`
    /// offers at `now`, with the desk's calendars unless `choices` says otherwise.
    func meetingOffers(
        _ events: [CalendarEvent], on date: Date = monday(12), choices: CalendarChoices? = nil, at now: Date,
    ) throws -> MeetingOffers {
        try MeetingOffers(offDay(events, on: date, choices: choices), in: context, now: now)
    }

    /// The offer of `meeting` alone on its day, as ``offerLine(_:)``
    /// writes it, or `not counted` when it offers nothing at all.
    func offerLine(
        of meeting: CalendarEvent, choices: CalendarChoices? = nil, at now: Date = monday(12),
    ) throws -> String {
        let offers = try meetingOffers([meeting], on: meeting.start, choices: choices, at: now)
        return offers.offer(for: meeting).map(DontBurnCoreTests.offerLine) ?? "not counted"
    }
}

/// `offer` as `step workspace [choices]`, `-` for no step or no workspace,
/// then `counted for <workspace>` and `added` when they hold.
func offerLine(_ offer: MeetingOffer) -> String {
    let step = offer.step.map { "\($0)" } ?? "-"
    let choices = offer.choices.map(\.name).joined(separator: " ")
    var line = "\(step) \(offer.workspace?.name ?? "-") [\(choices)]"
    if let countedFor = offer.countedFor {
        line += " counted for \(countedFor.name)"
    }
    if offer.isAdded {
        line += " added"
    }
    return line
}

/// One meeting of the Acme calendar and what it offers at Monday noon.
struct OfferCase: Sendable, CustomTestStringConvertible {
    let name: String
    let start: Date
    let end: Date
    /// The offer with the Acme calendar in Acme.
    let inAcme: String
    /// The offer with the Acme calendar in no workspace.
    let inNone: String

    var testDescription: String {
        name
    }
}

private let offerCases = [
    OfferCase(
        name: "yesterday", start: local(12, 6, 10), end: local(12, 6, 11),
        inAcme: "add Acme [Acme Globex Personal]", inNone: "add - [Acme Globex Personal]",
    ),
    OfferCase(
        name: "earlier today", start: monday(9), end: monday(10),
        inAcme: "add Acme [Acme Globex Personal]", inNone: "add - [Acme Globex Personal]",
    ),
    OfferCase(
        name: "ended right now", start: monday(11), end: noon,
        inAcme: "add Acme [Acme Globex Personal]", inNone: "add - [Acme Globex Personal]",
    ),
    OfferCase(name: "under way", start: monday(11, 30), end: monday(12, 30), inAcme: "- - []", inNone: "- - []"),
    OfferCase(name: "starting right now", start: noon, end: monday(13), inAcme: "- - []", inNone: "- - []"),
    OfferCase(
        name: "later today", start: monday(14), end: monday(15),
        inAcme: "count Acme [Acme]", inNone: "count - [Acme Globex Personal]",
    ),
    OfferCase(
        name: "tomorrow", start: tuesday(10), end: tuesday(11),
        inAcme: "count Acme [Acme]", inNone: "count - [Acme Globex Personal]",
    ),
]

@Test(arguments: offerCases)
func `a meeting offers Add once it is over, Count before it starts and nothing while under way`(
    _ meeting: OfferCase,
) throws {
    let desk = try Desk()
    let event = calendarEvent("Design review", meeting.start, meeting.end)

    #expect(try desk.offerLine(of: event) == meeting.inAcme)
    #expect(try desk.offerLine(of: event, choices: acmeWithNoWorkspace(desk)) == meeting.inNone)
    // Nothing is offered before an add or a count, so nothing can be taken back.
    let offers = try desk.meetingOffers([event], on: meeting.start, at: noon)
    #expect(try #require(offers.offer(for: event)).canRemove == false)
}

@Test func `a count leaves out a workspace that is off during the meeting, and an archived one`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(0), in: prague, for: desk.personal)
    let later = calendarEvent("Design review", monday(14), monday(15))
    let tomorrow = calendarEvent("Planning", tuesday(10), tuesday(11))

    #expect(try desk.offerLine(of: later, choices: acmeWithNoWorkspace(desk)) == "count - [Acme Globex]")
    // Personal's day off is Monday's, so Tuesday's meeting offers it again.
    #expect(try desk.offerLine(of: tomorrow, choices: acmeWithNoWorkspace(desk)) == "count - [Acme Globex Personal]")

    desk.globex.isArchived = true
    try desk.context.save()
    #expect(try desk.offerLine(of: later, choices: acmeWithNoWorkspace(desk)) == "count - [Acme]")
    #expect(try desk.offerLine(of: tomorrow, choices: acmeWithNoWorkspace(desk)) == "count - [Acme Personal]")
}

@Test func `a meeting of a workspace that is off, or archived, offers no count`() throws {
    let desk = try Desk()
    let later = calendarEvent("Design review", monday(14), monday(15))

    try desk.timeOff.takeDayOff(monday(0), in: prague, for: desk.acme)
    // The day off makes the meeting "not counted", which offers nothing.
    #expect(try desk.offerLine(of: later) == "not counted")
    try desk.timeOff.takeBackDayOff(monday(0), in: prague, for: desk.acme)
    #expect(try desk.offerLine(of: later) == "count Acme [Acme]")

    desk.acme.isArchived = true
    try desk.context.save()
    #expect(try desk.offerLine(of: later) == "- - []")
}

@Test func `a meeting with no key offers nothing on any day`() throws {
    let desk = try Desk()
    for (start, end) in [(monday(9), monday(10)), (monday(14), monday(15)), (tuesday(10), tuesday(11))] {
        let keyless = CalendarEvent(id: "keyless", key: "", calendarID: acmeTeam, title: "Sync", start: start, end: end)
        #expect(try desk.offerLine(of: keyless) == "- - []")
    }
}

@Test func `an added meeting offers only its removal, on a past day too`() throws {
    let desk = try Desk()
    for meeting in [
        calendarEvent("Yesterday's review", local(12, 6, 10), local(12, 6, 11)),
        calendarEvent("Morning review", monday(9), monday(10)),
    ] {
        try desk.engine.take(meeting, in: desk.acme.id, at: noon)

        #expect(try desk.offerLine(of: meeting) == "remove - [] added")
        let offers = try desk.meetingOffers([meeting], on: meeting.start, at: noon)
        #expect(try #require(offers.offer(for: meeting)).canRemove)
    }
}

@Test(arguments: [false, true])
func `a counted meeting offers its removal until it is over, then Add as meeting in the slot's workspace alone`(
    calendarHasWorkspace: Bool,
) throws {
    let desk = try Desk()
    let choices = calendarHasWorkspace ? desk.calendars : acmeWithNoWorkspace(desk)
    let review = calendarEvent("Design review", monday(14), monday(15))
    let slotWorkspace = calendarHasWorkspace ? desk.acme : desk.globex

    try desk.engine.count(review, for: slotWorkspace.id, at: morning)

    let counted = "counted for \(slotWorkspace.name)"
    #expect(try desk.offerLine(of: review, choices: choices, at: noon) == "remove - [] \(counted)")
    #expect(try desk.offerLine(of: review, choices: choices, at: monday(14, 30)) == "remove - [] \(counted)")
    // Over and not taken: one button in the slot's workspace, even with a calendar of none.
    #expect(
        try desk.offerLine(of: review, choices: choices, at: monday(16))
            == "add \(slotWorkspace.name) [Acme Globex Personal] \(counted)",
    )
    let offers = try desk.meetingOffers([review], choices: choices, at: monday(16))
    #expect(try #require(offers.offer(for: review)).canRemove)

    try desk.engine.take(review, in: slotWorkspace.id, at: monday(16))
    // The slot stays until Remove, so it is still named.
    #expect(try desk.offerLine(of: review, choices: choices, at: monday(16)) == "remove - [] \(counted) added")
}

@Test func `the offers of a day leave out the meetings that do not count, and give each counted one its own`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(0), in: prague, for: desk.globex)
    let earlier = calendarEvent("Acme weekly", monday(9), monday(10))
    let later = calendarEvent("Acme design review", monday(14), monday(15))
    let globex = calendarEvent("Globex planning", monday(15), monday(16), in: globexProjects)

    let offers = try desk.meetingOffers([earlier, later, globex], at: noon)

    #expect(offers.offers.map(offerLine) == ["add Acme [Acme Globex Personal]", "count Acme [Acme]"])
    #expect(offers.offer(for: globex) == nil)
}

// MARK: - What Return and Delete take

/// What Return and Delete take on the offer of `meeting` alone on its day at
/// `now`, as `return / delete`, `-` for nothing.
private func keySteps(
    _ desk: Desk, _ meeting: CalendarEvent, choices: CalendarChoices? = nil, at now: Date = noon,
) throws -> String {
    let offers = try desk.meetingOffers([meeting], on: meeting.start, choices: choices, at: now)
    let offer = try #require(offers.offer(for: meeting))
    return "\(offer.stepOnReturn.map { "\($0)" } ?? "-") / \(offer.stepOnDelete.map { "\($0)" } ?? "-")"
}

@Test func `the Return key adds a meeting not tracked or counts one not started, and Delete does nothing yet`() throws {
    let desk = try Desk()
    let yesterday = calendarEvent("Yesterday's review", local(12, 6, 10), local(12, 6, 11))
    let earlier = calendarEvent("Morning review", monday(9), monday(10))
    let later = calendarEvent("Design review", monday(14), monday(15))
    let tomorrow = calendarEvent("Planning", tuesday(10), tuesday(11))
    let underWay = calendarEvent("Standup", monday(11, 30), monday(12, 30))

    // With the calendar's one workspace, and with none, which the dialog asks for.
    for choices in [desk.calendars, acmeWithNoWorkspace(desk)] {
        #expect(try keySteps(desk, yesterday, choices: choices) == "add / -")
        #expect(try keySteps(desk, earlier, choices: choices) == "add / -")
        #expect(try keySteps(desk, later, choices: choices) == "count / -")
        #expect(try keySteps(desk, tomorrow, choices: choices) == "count / -")
        // Under way it offers nothing, so neither key takes anything.
        #expect(try keySteps(desk, underWay, choices: choices) == "- / -")
    }
}

@Test func `the Delete key removes an added or counted meeting, and Return adds a counted one once it ends`() throws {
    let desk = try Desk()
    let earlier = calendarEvent("Morning review", monday(9), monday(10))
    let review = calendarEvent("Design review", monday(14), monday(15))
    try desk.engine.take(earlier, in: desk.acme.id, at: noon)
    try desk.engine.count(review, for: desk.acme.id, at: noon)

    #expect(try keySteps(desk, earlier) == "- / remove")
    #expect(try keySteps(desk, review) == "- / remove")
    // Under way, its slot keeps counting it, so Delete still takes it back.
    #expect(try keySteps(desk, review, at: monday(14, 30)) == "- / remove")
    // Over and not taken: Return adds it, and Delete still takes the count back.
    #expect(try keySteps(desk, review, at: monday(16)) == "add / remove")
    try desk.engine.take(review, in: desk.acme.id, at: monday(16))
    #expect(try keySteps(desk, review, at: monday(16)) == "- / remove")
}
