@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: the panel asks once about a meeting during which a block worked,
// after it is over, and Today marks a meeting that can be added as not
// tracked. Nothing becomes an entry without his click. The app launched at
// nine, and Acme runs a block of two hours from then unless a test says otherwise.

/// The meeting the panel asks about at `now` minutes after nine, with the
/// question started at `askedAfter`, nine unless said otherwise.
private func asked(
    _ desk: Desk, about events: [CalendarEvent], at now: Double, askedAfter: Date = nine,
    engine: TimerEngine? = nil,
) throws -> CalendarEvent? {
    let engine = engine ?? desk.engine
    _ = try engine.settle(at: at(now))
    return try MeetingQuestion(askedAfter: askedAfter).meeting(in: dayOfNine(events), with: engine, at: at(now))
}

/// Today's timeline at `now` minutes after nine, with `meetings`.
private func today(_ desk: Desk, meetings: MeetingDay?, at now: Double) throws -> DayTimeline {
    _ = try desk.engine.settle(at: at(now))
    return try DayTimeline(
        day: nine, entries: DayLog(day: nine, in: desk.context, now: at(now), calendar: prague).items,
        meetings: meetings, choices: bothCounted, in: desk.context, now: at(now), calendar: prague,
    )
}

/// The titles of the meetings `timeline` marks as not tracked.
private func notTracked(_ timeline: DayTimeline) -> [String] {
    timeline.items.compactMap { item in
        guard item.isNotTracked, case let .meeting(meeting) = item.kind else { return nil }
        return meeting.title
    }
}

// MARK: - When the panel asks

@Test func `the panel asks about a meeting only once it is over, never while it runs`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)

    #expect(try asked(desk, about: [review], at: 30) == nil)
    #expect(try asked(desk, about: [review], at: 40) == review)
    #expect(try asked(desk, about: [review], at: 90) == review)
}

@Test func `the panel asks about the latest meeting that ended, and one answer stops both`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let planning = meetingEvent(45, 60, title: "Planning", in: globexProjects)
    let day = dayOfNine([review, planning])
    var question = MeetingQuestion(askedAfter: nine)
    _ = try desk.engine.settle(at: at(65))

    #expect(try question.meeting(in: day, with: desk.engine, at: at(65)) == planning)

    question.answer(planning)

    #expect(question.askedAfter == at(60))
    #expect(try question.meeting(in: day, with: desk.engine, at: at(65)) == nil)
    #expect(try desk.engine.offers(review, at: at(65)))
    #expect(try desk.engine.offers(planning, at: at(65)))
}

@Test func `the answer Not a meeting changes nothing, is not asked again, and Today still marks it`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let day = dayOfNine([review])
    var question = MeetingQuestion(askedAfter: nine)
    _ = try desk.engine.settle(at: at(50))
    let shown = try #require(try question.meeting(in: day, with: desk.engine, at: at(50)))

    question.answer(shown)

    #expect(try pieces(desk.context) == [work(0, nil)])
    for minute in [50.0, 90, 200] {
        _ = try desk.engine.settle(at: at(minute))
        #expect(try question.meeting(in: day, with: desk.engine, at: at(minute)) == nil)
    }
    #expect(try notTracked(today(desk, meetings: day, at: 90)) == ["Design review"])
}

@Test func `a meeting with no block work is never asked about, though Today offers it`() throws {
    let idle = try Desk()
    let review = meetingEvent(20, 40)
    #expect(try asked(idle, about: [review], at: 50) == nil)
    #expect(try idle.engine.offers(review, at: at(50)))

    let paused = try acmeBlock()
    try paused.engine.pause(at: at(15))
    #expect(try asked(paused, about: [review], at: 50) == nil)
    #expect(try paused.engine.offers(review, at: at(50)))
}

@Test func `a meeting taken is not asked about, and Today no longer marks it`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)

    try desk.engine.take(review, in: desk.acme.id, at: at(45))

    #expect(try asked(desk, about: [review], at: 50) == nil)
    #expect(try notTracked(today(desk, meetings: dayOfNine([review]), at: 50)).isEmpty)
}

// MARK: - A restart

@Test func `after a restart past the meeting's end the panel does not ask, and Today still offers it`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let restarted = desk.restarted()

    #expect(try asked(desk, about: [review], at: 50, askedAfter: at(45), engine: restarted.engine) == nil)
    #expect(try restarted.engine.offers(review, at: at(50)))
}

@Test func `after a restart in the middle of the meeting the panel asks once it is over`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let restarted = desk.restarted()

    #expect(try asked(desk, about: [review], at: 35, askedAfter: at(30), engine: restarted.engine) == nil)
    #expect(try asked(desk, about: [review], at: 41, askedAfter: at(30), engine: restarted.engine) == review)
}

// MARK: - Only with his click

@Test func `nothing becomes a meeting entry without his click, while the meeting ends, is asked and is shown`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let day = dayOfNine([review])

    try desk.engine.tick(from: 0, to: 60)
    #expect(try asked(desk, about: [review], at: 60) == review)
    #expect(try desk.engine.offers(review, at: at(60)))
    #expect(try notTracked(today(desk, meetings: day, at: 60)) == ["Design review"])

    #expect(try pieces(desk.context) == [work(0, nil)])
    #expect(try entries(desk.context).allSatisfy { $0.calendarEventKey == nil && $0.source == .timer })
}

@Test func `today marks only a meeting that is over and can still be added`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let planning = meetingEvent(45, 70, title: "Planning", in: globexProjects)
    let day = dayOfNine([review, planning])

    let timeline = try today(desk, meetings: day, at: 50)

    #expect(notTracked(timeline) == ["Design review"])
    #expect(timeline.items.filter(\.isNotTracked).count == 1)
}

// MARK: - With no calendar

@Test func `with no calendar, or none that counts, nothing is asked and nothing is marked`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    _ = try desk.engine.settle(at: at(50))
    let question = MeetingQuestion(askedAfter: nine)
    let declined = CalendarEvent(
        id: "Declined", calendarID: acmeTeam, title: "Declined", start: at(20), end: at(40), answer: .declined,
    )

    for day in [nil, dayOfNine([review], choices: CalendarChoices([])), dayOfNine([declined])] {
        #expect(try question.meeting(in: day, with: desk.engine, at: at(50)) == nil)
        let timeline = try today(desk, meetings: day, at: 50)
        #expect(timeline.items.allSatisfy { !$0.isNotTracked })
        #expect(!timeline.items.contains {
            if case .meeting = $0.kind {
                true
            } else {
                false
            }
        })
    }
    #expect(try pieces(desk.context) == [work(0, nil)])
}

// MARK: - The rhythm

@Test(arguments: [acmeTeam, globexProjects])
func `the rhythm reads a meeting entry inside a block as focus, as it reads work`(calendarID: String) throws {
    let taken = try runningOn25(minutes: 120)
    let plain = try runningOn25(minutes: 120)
    let workspace = calendarID == acmeTeam ? taken.acme : taken.globex

    try taken.engine.take(meetingEvent(20, 40, in: calendarID), in: workspace.id, at: at(41))

    #expect(try pieces(taken.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    #expect(try checkedRhythm(taken.engine, at: at(41)) == checkedRhythm(plain.engine, at: at(41)))
    #expect(try checkedRhythm(taken.engine, at: at(70)) == checkedRhythm(plain.engine, at: at(70)))
}
