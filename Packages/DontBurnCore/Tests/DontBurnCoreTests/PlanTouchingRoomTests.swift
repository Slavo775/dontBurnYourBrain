@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #218: an item the plan accepts beside another, because the two only
// touch in whole minutes, stays as planned when a calendar reading makes
// room for meetings and when an insert is undone, and every part they cut
// or give back ends in the minute its time does. A minute more still makes
// room or refuses. Monday 7 December 2026 in Prague, planned at 8:00, with
// the helpers of ``PlanTouchingTests`` and ``PlanRoomFixture``.

// MARK: - Making room for meetings

// Each calendar reading makes room in the plan. A meeting that only touches
// an item in whole minutes takes nothing from it, so Today shows no "Plan
// adjusted for a meeting".

@MainActor
@Test(arguments: [23, 40])
func `a meeting at the minute a block ends a few seconds into makes no room in it`(second: Int) throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(11, 0, second: second), 60)

    #expect(try desk.makeRoom([roomMeeting("K", monday(12), monday(13))]) == nil)

    #expect(block.plannedStart == monday(11, 0, second: second))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
    #expect(try desk.roomLines() == ["Acme 11:00+60"])
}

@MainActor
@Test func `a meeting that ends a few seconds into the minute a block starts makes no room in it`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(13), 60)

    #expect(try desk.makeRoom([roomMeeting("K", monday(12, 0, second: 30), monday(13, 0, second: 30))]) == nil)

    #expect(block.plannedStart == monday(13))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
    #expect(try desk.roomLines() == ["Acme 13:00+60"])
}

@MainActor
@Test func `a meeting one minute into a block still makes room in it, whatever seconds it has`() throws {
    let atEnd = try Desk()
    try atEnd.plan(atEnd.acme, monday(11), 60)
    let atStart = try Desk()
    try atStart.plan(atStart.acme, monday(13), 60)

    let end = try atEnd.makeRoom([roomMeeting("K", monday(11, 59), monday(13))])
    let start = try atStart.makeRoom([roomMeeting("K", monday(12, 0, second: 30), monday(13, 1, second: 30))])

    #expect(end?.meetings == [stretch(monday(11, 59), monday(13))])
    #expect(try atEnd.roomLines() == ["Acme 11:00+59 of 11:00+60 for K"])
    #expect(start?.meetings == [stretch(monday(12, 0, second: 30), monday(13, 1, second: 30))])
    #expect(try atStart.roomLines() == ["Acme 13:01+59 of 13:00+60 for K"])
}

@MainActor
@Test
func `a meeting a block only touches is not named beside one that cuts it, and takes nothing once alone`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(11, 0, second: 40), 60)
    let cutting = roomMeeting("M1", monday(11, 15), monday(11, 30))
    let touching = roomMeeting("M2", monday(12), monday(13))

    let adjustment = try desk.makeRoom([cutting, touching])

    #expect(adjustment?.meetings == [stretch(monday(11, 15), monday(11, 30))])
    #expect(try desk.roomLines() == ["Acme 11:00+15 of 11:00+60 for M1", "Acme 11:30+30 of 11:00+60 for M1"])

    #expect(try desk.makeRoom([touching]) == nil)

    #expect(try desk.roomLines() == ["Acme 11:00+60"])
    #expect(block.plannedStart == monday(11, 0, second: 40))
    #expect(block.plannedMinutes == 60)
    #expect(block.roomOriginalID == nil)
}

@MainActor
@Test func `a block gets its whole time back beside a block it only touches in whole minutes`() throws {
    let desk = try Desk()
    let globex = try desk.plan(desk.globex, monday(11, 0, second: 40), 60)
    try desk.plan(desk.personal, monday(12), 30)

    try desk.makeRoom([roomMeeting("M1", monday(11, 15), monday(11, 45))])
    #expect(try desk.roomLines() == [
        "Globex 11:00+15 of 11:00+60 for M1", "Globex 11:45+15 of 11:00+60 for M1", "Personal 12:00+30",
    ])

    #expect(try desk.makeRoom([]) == nil)

    #expect(try desk.roomLines() == ["Globex 11:00+60", "Personal 12:00+30"])
    #expect(globex.plannedStart == monday(11, 0, second: 40))
    #expect(globex.plannedMinutes == 60)
}

// MARK: - Undoing an insert

@MainActor
@Test(arguments: [false, true])
func `undoing an insert gives a block back beside a block it only touches in whole minutes`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let insertion = try formAdd(desk, desk.acme, monday(10, 30), 30, on: day)
    try desk.add(desk.personal, monday(11), 30, on: day)

    #expect(throws: Never.self) { try desk.planner.undo(insertion, now: morning) }

    #expect(try desk.roomLines() == ["Globex 10:00+60", "Personal 11:00+30"])
    #expect(globex.plannedStart == monday(10, 0, second: 23))
    #expect(globex.plannedMinutes == 60)
}

@MainActor
@Test(arguments: [false, true])
func `undoing an insert is refused by a block one minute into the time it gives back`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    try desk.add(desk.globex, monday(10, 0, second: 23), 60, on: day)
    let insertion = try formAdd(desk, desk.acme, monday(10, 30), 29, on: day)
    try desk.add(desk.personal, monday(10, 59), 30, on: day)
    let before = try desk.roomLines()

    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(monday(10, 59), monday(11, 29))))) {
        try desk.planner.undo(insertion, now: morning)
    }
    #expect(try desk.roomLines() == before)
}

// MARK: - Every part ends in the minute its time does

// A part of a block cut for a meeting or an insert, or given back once the
// meeting goes, keeps its start to the second and counts its length in the
// whole minutes from its start's minute to its end's. So it never ends a
// minute into a neighbour that starts a few seconds into the minute it ends.

/// Each planned block and break of Monday with `events` at `now` that
/// something lies in the way of, as ``roomLine(_:)`` reads it.
private func blocked(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date = morning) throws -> [String] {
    let plan = try DayPlan(desk.roomDay(events), in: desk.context, now: now)
    return (plan.blocks + plan.breaks).filter { plan.obstacle(for: $0) != nil }.map(roomLine)
}

@MainActor
@Test func `a block given back beside an item in its old gap ends where its neighbour starts`() throws {
    let desk = try Desk()
    let globex = try desk.plan(desk.globex, monday(11, 1, second: 40), 119)
    try desk.plan(desk.personal, monday(13), 30)
    let meeting = roomMeeting("K", monday(11, 15), monday(11, 30))

    try desk.makeRoom([meeting])
    #expect(try desk.roomLines() == ["Globex 11:30+90 of 11:01+119 for K", "Personal 13:00+30"])
    try desk.planner.add(desk.acme, at: monday(11), minutes: 15, on: desk.roomDay([meeting]), now: morning)

    #expect(try desk.makeRoom([]) == nil)

    #expect(try desk.roomLines() == ["Acme 11:00+15", "Globex 11:15+105", "Personal 13:00+30"])
    #expect(globex.plannedStart == monday(11, 15))
    #expect(try blocked(desk).isEmpty)
}

@MainActor
@Test(arguments: [(block: 0, neighbour: 0), (block: 40, neighbour: 31)])
func `a block cut for a meeting ends where a neighbour a few seconds into its minute starts`(
    block: Int, neighbour: Int,
) throws {
    let meeting = roomMeeting("K", monday(12, 30), monday(12, 45))
    let besideBlock = try Desk()
    try besideBlock.plan(besideBlock.globex, monday(11, 0, second: block), 120)
    try besideBlock.plan(besideBlock.personal, monday(13, 0, second: neighbour), 30)
    let besideMeeting = try Desk()
    try besideMeeting.plan(besideMeeting.globex, monday(11, 0, second: block), 120)
    let next = roomMeeting("N", monday(13, 0, second: neighbour), monday(13, 30))

    let adjustment = try besideBlock.makeRoom([meeting])
    let nextAdjustment = try besideMeeting.makeRoom([meeting, next])

    let parts = ["Globex 11:00+90 of 11:00+120 for K", "Globex 12:45+15 of 11:00+120 for K"]
    #expect(try besideBlock.roomLines() == parts + ["Personal 13:00+30"])
    #expect(try besideMeeting.roomLines() == parts)
    #expect(adjustment?.meetings == [stretch(monday(12, 30), monday(12, 45))])
    #expect(nextAdjustment?.meetings == [stretch(monday(12, 30), monday(12, 45))])
    #expect(try blocked(besideBlock, [meeting]).isEmpty)
    #expect(try blocked(besideMeeting, [meeting, next]).isEmpty)
}

@MainActor
@Test func `an insert's part after the new item ends where a neighbour starts, and its undo puts it back`() throws {
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(10, 0, second: 40), 60, on: noCalendar)
    try desk.add(desk.personal, monday(11), 30, on: noCalendar)

    let insertion = try formAdd(desk, desk.acme, monday(10, 15), 15, on: noCalendar)

    #expect(try desk.roomLines() == ["Globex 10:00+15", "Acme 10:15+15", "Globex 10:30+30", "Personal 11:00+30"])
    #expect(try blocked(desk).isEmpty)

    try desk.planner.undo(insertion, now: morning)

    #expect(try desk.roomLines() == ["Globex 10:00+60", "Personal 11:00+30"])
    #expect(globex.plannedStart == monday(10, 0, second: 40))
    #expect(globex.plannedMinutes == 60)
}

@MainActor
@Test(arguments: [0, 1])
func `a stretch of seconds within one minute is never given back as a part of no minutes`(second: Int) throws {
    let desk = try Desk()
    try desk.plan(desk.globex, monday(11, 0, second: second), 120)
    let meeting = roomMeeting("K", monday(12, 30), monday(12, 46, second: 29))

    try desk.makeRoom([meeting])
    #expect(try desk.roomLines() == ["Globex 11:00+90 of 11:00+120 for K"])
    try desk.planner.add(desk.acme, at: monday(12, 46), minutes: 14, on: desk.roomDay([meeting]), now: morning)

    #expect(try desk.makeRoom([]) == nil)

    #expect(try desk.roomLines() == ["Globex 11:00+106", "Acme 12:46+14"])
    #expect(try blocked(desk).isEmpty)
}

/// Every stored block and break to the second, in a fixed order, to see whether a run changed any.
private func records(_ desk: Desk) throws -> [String] {
    try desk.context.fetch(FetchDescriptor<TimeBlock>()).map {
        let start = $0.plannedStart.timeIntervalSinceReferenceDate
        return "\($0.id) \(start)+\($0.plannedMinutes) \($0.stateRaw) \($0.roomMeetingKeys ?? "-")"
    }.sorted()
}

/// Makes room for `events` at `now` and checks what every run must leave: no
/// record of no minutes, nothing in the way of a planned item, and nothing a
/// second run changes. Returns what took time.
@discardableResult
private func settled(
    _ desk: Desk, _ events: [CalendarEvent], _ note: String, at now: Date = morning,
) throws -> RoomAdjustment? {
    let adjustment = try desk.makeRoom(events, at: now)
    let after = try records(desk)
    #expect(try desk.context.fetch(FetchDescriptor<TimeBlock>()).allSatisfy { $0.plannedMinutes > 0 }, "\(note)")
    #expect(try blocked(desk, events, at: now).isEmpty, "\(note)")
    #expect(try desk.makeRoom(events, at: now) == nil, "\(note)")
    #expect(try records(desk) == after, "\(note)")
    return adjustment
}

// The sweep: a block of two hours from 11:00 a few seconds in, a neighbour
// that touches its end, a planned block or a meeting, and a meeting from
// 11:10 to 11:30 that cuts it, which drops the part from 11:00 to 11:10.
// Then that meeting goes, with an item planned from 11:00 to 11:10 or with
// nothing there. Every time has 0, 29, 30 or 59 seconds past its minute.
@Test(arguments: [0, 29, 30, 59])
func `every part made or given back ends in the minute its time does, whatever seconds its neighbours have`(
    block: Int,
) throws {
    let seconds = [0, 29, 30, 59]
    let desk = try Desk()
    for neighbour in seconds {
        for cut in seconds {
            for meetingAfter in [false, true] {
                for itemInGap in [false, true] {
                    let note = "block :\(block), neighbour :\(neighbour), meeting :\(cut), "
                        + "\(meetingAfter ? "meeting" : "block") after, \(itemInGap ? "item" : "nothing") in the gap"
                    try desk.context.fetch(FetchDescriptor<TimeBlock>()).forEach(desk.context.delete)
                    try desk.context.save()
                    let globex = try desk.plan(desk.globex, monday(11, 0, second: block), 120)
                    let next = meetingAfter ? [roomMeeting("N", monday(13, 0, second: neighbour), monday(13, 30))] : []
                    if !meetingAfter {
                        try desk.plan(desk.personal, monday(13, 0, second: neighbour), 30)
                    }
                    let meeting = roomMeeting("K", monday(11, 10, second: cut), monday(11, 30, second: cut))

                    let adjustment = try settled(desk, [meeting] + next, note)
                    #expect(adjustment?.meetings == [stretch(meeting.start, meeting.end)], "\(note)")
                    if itemInGap {
                        try desk.planner.add(
                            desk.acme, at: monday(11), minutes: 10, on: desk.roomDay([meeting] + next), now: morning,
                        )
                    }
                    #expect(try settled(desk, next, note) == nil, "\(note)")

                    let back = itemInGap ? monday(11, 10) : monday(11, 0, second: block)
                    #expect(globex.plannedStart == back, "\(note)")
                    #expect(globex.plannedMinutes == (itemInGap ? 110 : 120), "\(note)")
                    #expect(globex.roomOriginalID == nil, "\(note)")
                }
            }
        }
    }
}

// MARK: - Time left after a started part

// Once a part of a cut block starts, the time given back runs from that
// part's planned end to the original's end. As the part ends in the minute
// the original does, what is left may lie within that minute, and then
// nothing comes back.

/// The planned blocks of `desk` on Monday, by start.
private func plannedParts(_ desk: Desk) throws -> [TimeBlock] {
    try desk.dayPlan(desk.day(), at: morning).blocks.sorted { $0.plannedStart < $1.plannedStart }
}

@Test(arguments: [false, true])
func `the seconds left after a started part are never given back as a part of no minutes`(meetingStays: Bool) throws {
    let desk = try Desk()
    try desk.plan(desk.globex, monday(11, 0, second: 40), 120)
    let meeting = roomMeeting("K", monday(12), monday(12, 30))
    try desk.makeRoom([meeting])
    #expect(try desk.roomLines() == ["Globex 11:00+60 of 11:00+120 for K", "Globex 12:30+30 of 11:00+120 for K"])
    let later = try #require(try plannedParts(desk).last)
    try desk.engine.start(planned: later, at: monday(12, 30))

    let adjustment = try settled(desk, meetingStays ? [meeting] : [], "", at: monday(12, 35))

    #expect(adjustment == nil)
    #expect(try desk.roomLines() == ["Globex 11:00+60", "Globex 12:30+30 running"])
}

@Test func `a whole minute left after a started part is still given back`() throws {
    let desk = try Desk()
    try desk.plan(desk.globex, monday(11, 0, second: 40), 120)
    let meeting = roomMeeting("K", monday(12), monday(12, 30))
    try desk.makeRoom([meeting, roomMeeting("K2", monday(12, 50), monday(13, 10))])
    #expect(try desk.roomLines() == ["Globex 11:00+60 of 11:00+120 for K,K2", "Globex 12:30+20 of 11:00+120 for K,K2"])
    let later = try #require(try plannedParts(desk).last)
    try desk.engine.start(planned: later, at: monday(12, 30))

    let adjustment = try settled(desk, [meeting], "", at: monday(12, 35))

    #expect(adjustment == nil)
    #expect(try desk.roomLines() == ["Globex 11:00+60", "Globex 12:30+20 running", "Globex 12:50+10"])
}

/// The sweep: a block of two hours from 11:00 a few seconds in, cut by a
/// meeting from 12:00 to 12:30 on the minute or 30 seconds in. Its first or
/// its later part starts, and the next reading comes with the meeting there
/// or gone.
@Test(arguments: [0, 20, 40, 59])
func `nothing of no minutes is left after a started part, whatever seconds the block and its meeting have`(
    block: Int,
) throws {
    for cut in [0, 30] {
        for startsLater in [false, true] {
            for meetingStays in [false, true] {
                let note = "block :\(block), meeting :\(cut), \(startsLater ? "later" : "first") part started, "
                    + "meeting \(meetingStays ? "stays" : "goes")"
                let desk = try Desk()
                try desk.plan(desk.globex, monday(11, 0, second: block), 120)
                let meeting = roomMeeting("K", monday(12, 0, second: cut), monday(12, 30, second: cut))
                try settled(desk, [meeting], note)
                let parts = try plannedParts(desk)
                #expect(parts.count == 2, "\(note)")
                let part = try #require(startsLater ? parts.last : parts.first)
                let start = part.plannedStart
                try desk.engine.start(planned: part, at: start)

                #expect(try settled(desk, meetingStays ? [meeting] : [], note, at: start + 300) == nil, "\(note)")
            }
        }
    }
}
