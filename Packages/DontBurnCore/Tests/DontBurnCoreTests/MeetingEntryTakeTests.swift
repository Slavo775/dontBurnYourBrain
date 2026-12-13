@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: taking a meeting makes its block work a meeting entry inside the
// block and its empty time a meeting entry with no block, and leaves the
// rest. Acme runs a block of two hours from nine unless a test says otherwise.

// MARK: - Where the meeting lies

@Test func `a meeting inside a block becomes a meeting entry in it, and the block's end does not move`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    #expect(try desk.engine.offers(review, at: at(50)))

    try desk.engine.take(review, in: desk.acme.id, at: at(50))

    #expect(try pieces(desk.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    #expect(try inBlock(desk.context) == [true, true, true])
    try expectMade(from: review, count: 1, in: desk.context)
    let status = try desk.engine.settle(at: at(50))
    #expect(status.state == .working)
    #expect(status.plannedEnd == at(120))
    #expect(try !desk.engine.offers(review, at: at(50)))
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a meeting that starts before the block takes its empty time with no block and its work in the block`(
) throws {
    let desk = try acmeBlock(from: 30)
    let review = meetingEvent(10, 50)

    try desk.engine.take(review, in: desk.acme.id, at: at(60))

    #expect(try pieces(desk.context) == [meeting(10, 30), meeting(30, 50), work(50, nil)])
    #expect(try inBlock(desk.context) == [false, true, true])
    try expectMade(from: review, count: 2, in: desk.context)
    #expect(try entries(desk.context).map(\.workspace) == [desk.acme, desk.acme, desk.acme])
    #expect(try desk.engine.settle(at: at(60)).plannedEnd == at(150))
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a meeting that outlasts the block ends the block where it ended and takes the rest with no block`(
) throws {
    let desk = try acmeBlock(minutes: 60)
    let review = meetingEvent(40, 90)

    try desk.engine.take(review, in: desk.acme.id, at: at(100))

    #expect(try pieces(desk.context) == [work(0, 40), meeting(40, 60), meeting(60, 90)])
    #expect(try inBlock(desk.context) == [true, true, false])
    try expectMade(from: review, count: 2, in: desk.context)
    #expect(try desk.engine.settle(at: at(100)) == .idle)
    #expect(try blocks(desk.context).map(\.state) == [.done])
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: [false, true])
func `two meetings that overlap each take only what the other left, in either order`(laterFirst: Bool) throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 50)
    let planning = meetingEvent(40, 70, title: "Planning")

    for meeting in laterFirst ? [planning, review] : [review, planning] {
        #expect(try desk.engine.offers(meeting, at: at(80)))
        try desk.engine.take(meeting, in: desk.acme.id, at: at(80))
    }

    let parting: Double = laterFirst ? 40 : 50
    #expect(try pieces(desk.context) == [work(0, 20), meeting(20, parting), meeting(parting, 70), work(70, nil)])
    try expectMade(from: review, count: 1, in: desk.context)
    try expectMade(from: planning, count: 1, in: desk.context)
    #expect(try entries(carrying: review, in: desk.context).first?.start == at(20))
    #expect(try entries(carrying: planning, in: desk.context).first?.end == at(70))
    #expect(try desk.engine.settle(at: at(80)).plannedEnd == at(120))
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a meeting inside one already taken is not offered, since all its time is meeting`() throws {
    let desk = try acmeBlock()
    try desk.engine.take(meetingEvent(20, 60), in: desk.acme.id, at: at(70))

    #expect(try !desk.engine.offers(meetingEvent(30, 50, title: "Planning"), at: at(70)))
}

// MARK: - Pauses, breaks and nothing running

@Test func `a meeting during a pause becomes a meeting entry with no block, and the paused block's end stays`(
) throws {
    let desk = try acmeBlock()
    try desk.engine.pause(at: at(20))
    let review = meetingEvent(25, 35)
    let endBefore = try desk.engine.settle(at: at(50)).plannedEnd

    #expect(try desk.engine.offers(review, at: at(50)))
    #expect(try !desk.engine.isWorked(review, at: at(50)))
    try desk.engine.take(review, in: desk.acme.id, at: at(50))

    #expect(try pieces(desk.context) == [work(0, 20), meeting(25, 35)])
    #expect(try inBlock(desk.context) == [true, false])
    let status = try desk.engine.settle(at: at(50))
    #expect(status.state == .paused)
    #expect(status.plannedEnd == endBefore)
    try desk.engine.resume(at: at(55))
    #expect(try pieces(desk.context) == [work(0, 20), meeting(25, 35), work(55, nil)])
    try expectHistoryKeepsRules(desk.context)
}

@Test func `with nothing running only the empty time becomes a meeting entry, in the workspace given`() throws {
    let desk = try Desk()
    let review = meetingEvent(20, 40, in: globexProjects)

    try desk.engine.take(review, in: desk.globex.id, at: at(50))

    let made = try entries(desk.context)
    #expect(made.map { Piece(kind: $0.kind, start: $0.start, end: $0.end) } == [meeting(20, 40)])
    #expect(made.first?.workspace == desk.globex)
    #expect(made.first?.block == nil)
    #expect(made.first?.project == nil)
    try expectMade(from: review, count: 1, in: desk.context)
    #expect(try desk.engine.settle(at: at(50)) == .idle)
}

@Test func `breaks stay, and only the work and empty time around them become meeting entries`() throws {
    let desk = try acmeBlock()
    try desk.engine.startBreak(minutes: 10, at: at(20))
    _ = try desk.engine.settle(at: at(40))
    #expect(try !desk.engine.offers(meetingEvent(20, 30, title: "Coffee"), at: at(40)))

    let review = meetingEvent(15, 35)
    try desk.engine.take(review, in: desk.acme.id, at: at(40))

    #expect(try pieces(desk.context) == [
        work(0, 15), meeting(15, 20), breakPiece(20, 30), meeting(30, 35), work(35, nil),
    ])
    try expectMade(from: review, count: 2, in: desk.context)
    #expect(try desk.engine.settle(at: at(40)).plannedEnd == at(120))
    try expectHistoryKeepsRules(desk.context)
}

@Test func `an entry typed by hand stays as typed, and a meeting it fills is not offered`() throws {
    let desk = try Desk()
    let typed = try EntryEditor(context: desk.context).add(
        EntryDraft(start: at(20), end: at(40), workspace: desk.acme, note: "Notes"), at: at(45),
    )
    #expect(try !desk.engine.offers(meetingEvent(20, 40, title: "Sync"), at: at(50)))

    let review = meetingEvent(10, 50)
    try desk.engine.take(review, in: desk.acme.id, at: at(60))

    #expect(try pieces(desk.context) == [meeting(10, 20), work(20, 40), meeting(40, 50)])
    #expect(typed.kind == .work)
    #expect(typed.source == .manual)
    #expect(typed.note == "Notes")
    #expect(typed.calendarEventKey == nil)
    try expectMade(from: review, count: 2, in: desk.context)
}

@Test func `time answered Meeting about time away with no meeting named fills a meeting, so it is not offered`(
) throws {
    let desk = try acmeBlock()
    let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)
    try desk.engine.settle(away, as: .meeting, at: at(41))

    #expect(try !desk.engine.offers(meetingEvent(20, 40), at: at(50)))
    #expect(try desk.engine.offers(meetingEvent(10, 40), at: at(50)))
}

// MARK: - What is refused

@Test func `a meeting not over yet is not offered, and taking it changes nothing`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 60)

    #expect(try !desk.engine.offers(review, at: at(50)))
    #expect(throws: MeetingEntryError.notOver) { try desk.engine.take(review, in: desk.acme.id, at: at(50)) }
    #expect(try pieces(desk.context) == [work(0, nil)])
}

@Test func `empty time with no workspace for it is refused, and nothing changes`() throws {
    let desk = try Desk()
    let review = meetingEvent(20, 40)

    #expect(throws: MeetingEntryError.noWorkspace) { try desk.engine.take(review, in: nil, at: at(50)) }
    #expect(throws: MeetingEntryError.noWorkspace) { try desk.engine.take(review, in: UUID(), at: at(50)) }
    #expect(try entries(desk.context).isEmpty)
}

@Test func `a meeting with no key counts as taken, so it is never offered and never taken`() throws {
    let desk = try acmeBlock()
    let keyless = meetingEvent(20, 40, key: "")

    #expect(try desk.engine.isTaken(keyless))
    #expect(try !desk.engine.offers(keyless, at: at(50)))
    #expect(throws: MeetingEntryError.taken) { try desk.engine.take(keyless, in: desk.acme.id, at: at(50)) }
    #expect(try pieces(desk.context) == [work(0, nil)])
}

// MARK: - Never twice

@Test func `a meeting taken is not offered again after a restart, and taking it again is refused`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40, key: "event-1")
    try desk.engine.take(review, in: desk.acme.id, at: at(50))

    let restarted = desk.restarted()

    #expect(try restarted.engine.isTaken(review))
    #expect(try !restarted.engine.offers(review, at: at(60)))
    #expect(throws: MeetingEntryError.taken) { try restarted.engine.take(review, in: desk.acme.id, at: at(60)) }
    #expect(try pieces(restarted.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
}

@Test func `a meeting moved in the calendar keeps its key, so it is not offered again where it moved`() throws {
    let desk = try acmeBlock()
    try desk.engine.take(meetingEvent(20, 40, key: "event-1"), in: desk.acme.id, at: at(50))
    // The same event an hour later, with another identifier, as after a move to another calendar.
    let moved = CalendarEvent(
        id: "moved", key: "event-1", calendarID: globexProjects, title: "Design review", start: at(60), end: at(80),
    )

    #expect(try !desk.engine.offers(moved, at: at(90)))
    #expect(throws: MeetingEntryError.taken) { try desk.engine.take(moved, in: desk.globex.id, at: at(90)) }
    #expect(try pieces(desk.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    // Another occurrence of the event has a key of its own, and is offered.
    #expect(try desk.engine.offers(meetingEvent(60, 80, key: "event-1 1768471200"), at: at(90)))
}

@Test func `a clock moved back cannot start a block over a meeting entry made in the block before`() throws {
    let desk = try acmeBlock(minutes: 60)
    try desk.engine.take(meetingEvent(40, 60), in: desk.acme.id, at: at(70))

    try desk.engine.start(desk.globex, rhythm: .none, at: at(50))

    #expect(try blocks(desk.context).last?.plannedStart == at(60))
    try expectIntervalsKeepRules(desk.context)
}

/// Takes a meeting from 20 to 40 with nothing running and splits its entry at 30.
private func splitTaken(_ meeting: CalendarEvent, in desk: Desk) throws -> [TimeEntry] {
    try desk.engine.take(meeting, in: desk.acme.id, at: at(50))
    let first = try #require(try entries(carrying: meeting, in: desk.context).first)
    let second = try EntryEditor(context: desk.context).split(first, at: at(30), now: at(50), calendar: prague)
    return [first, second]
}

@Test func `a split meeting entry keeps the meeting's key on both halves, and on every piece of a half split again`(
) throws {
    let desk = try Desk()
    let review = meetingEvent(20, 40)
    let halves = try splitTaken(review, in: desk)
    try expectMade(from: review, count: 2, in: desk.restarted().context)

    try EntryEditor(context: desk.context).split(halves[1], at: at(35), now: at(50), calendar: prague)

    #expect(try pieces(desk.context) == [meeting(20, 30), meeting(30, 35), meeting(35, 40)])
    try expectMade(from: review, count: 3, in: desk.restarted().context)
}

@Test(arguments: [0, 1])
func `deleting either half of a split meeting entry leaves the meeting taken`(deleted: Int) throws {
    let desk = try Desk()
    let review = meetingEvent(20, 40)
    let halves = try splitTaken(review, in: desk)

    try EntryEditor(context: desk.context).delete(halves[deleted], at: at(50))

    try expectMade(from: review, count: 1, in: desk.context)
    #expect(try desk.engine.isTaken(review))
    #expect(try !desk.engine.offers(review, at: at(50)))
    #expect(throws: MeetingEntryError.taken) { try desk.engine.take(review, in: desk.acme.id, at: at(50)) }
}

@Test func `deleting both halves of a split meeting entry offers the meeting again`() throws {
    let desk = try Desk()
    let review = meetingEvent(20, 40)
    let editor = EntryEditor(context: desk.context)

    for half in try splitTaken(review, in: desk) {
        try editor.delete(half, at: at(50))
    }

    #expect(try !desk.engine.isTaken(review))
    #expect(try desk.engine.offers(review, at: at(50)))
}

@Test func `a split entry that is not a meeting leaves both halves with no meeting's key`() throws {
    let desk = try Desk()
    let entry = try insert(desk.context, desk.acme, at(-90), at(-30))

    let second = try EntryEditor(context: desk.context).split(entry, at: at(-60), now: nine, calendar: prague)

    #expect(try entries(desk.restarted().context).map(\.calendarEventKey) == [nil, nil])
    #expect(second.calendarEventKey == nil)
}
