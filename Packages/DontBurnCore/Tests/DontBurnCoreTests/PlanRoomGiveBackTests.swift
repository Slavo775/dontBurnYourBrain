@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #207: how the time comes back when a meeting goes or moves, and when
// it does not, see ``PlanRoomFixture``.

/// How a meeting stops taking time.
enum MeetingGoing: CaseIterable, Sendable {
    case declined
    case notGoing
    case removed
    case calendarNotCounted

    /// Makes room on `desk` once `meeting` in the Acme calendar is gone this way, at `now`.
    func makeRoom(for meeting: CalendarEvent, on desk: Desk, at now: Date) throws -> RoomAdjustment? {
        switch self {
        case .declined:
            try desk.makeRoom([roomMeeting(meeting.key, meeting.start, meeting.end, answer: .declined)], at: now)
        case .notGoing:
            try desk.makeRoom([meeting], skips: notGoingMark(meeting.key), at: now)
        case .removed:
            try desk.makeRoom([], at: now)
        case .calendarNotCounted:
            try desk.planner.makeRoom(
                for: [MeetingDay(monday(12), in: prague, events: [meeting], choices: counting((globexProjects, nil)))],
                now: now,
            )
        }
    }
}

// MARK: - Giving back

@MainActor
@Test(arguments: MeetingGoing.allCases)
func `a meeting that stops counting gives the block back whole, with its own record`(going: MeetingGoing) throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    try desk.makeRoom([meeting])

    #expect(try going.makeRoom(for: meeting, on: desk, at: monday(9)) == nil)

    #expect(try desk.roomLines() == ["Acme 10:00+120"])
    #expect(try desk.dayPlan(desk.day(), at: morning).blocks.map(\.id) == [block.id])
}

@MainActor
@Test(arguments: MeetingGoing.allCases)
func `a hidden block and a dropped part come back when the meeting goes`(going: MeetingGoing) throws {
    let desk = try Desk()
    let acme = try desk.plan(desk.acme, monday(10), 30)
    try desk.plan(desk.globex, monday(10, 45), 75)
    let meeting = roomMeeting("K", monday(10, 5), monday(10, 50))
    try desk.makeRoom([meeting])
    let taken = try desk.roomLines()

    _ = try going.makeRoom(for: meeting, on: desk, at: monday(9))

    #expect(taken == ["Acme 10:00+30 hidden of 10:00+30 for K", "Globex 10:50+70 of 10:45+75 for K"])
    #expect(try desk.roomLines() == ["Acme 10:00+30", "Globex 10:45+75"])
    #expect(try desk.plannedLines() == ["Acme 10:00+30", "Globex 10:45+75"])
    #expect(acme.isPlanned)
}

@MainActor
@Test func `a hidden block shows again once its meeting goes`() throws {
    let desk = try Desk()
    try desk.planBreak(monday(12), 30)
    try desk.makeRoom([roomMeeting("K", monday(11, 50), monday(12, 30))])
    #expect(try desk.plannedLines().isEmpty)

    try desk.makeRoom([])

    #expect(try desk.plannedLines() == ["Break 12:00+30"])
    #expect(try desk.roomLines() == ["Break 12:00+30"])
}

@MainActor
@Test func `when one of two meetings goes, the parts are cut again from the original by the other alone`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    let second = roomMeeting("K2", monday(11, 15), monday(11, 30))
    try desk.makeRoom([roomMeeting("K1", monday(10, 30), monday(10, 45)), second])

    try desk.makeRoom([second])

    #expect(try desk.roomLines() == ["Acme 10:00+75 of 10:00+120 for K2", "Acme 11:30+30 of 10:00+120 for K2"])
}

@MainActor
@Test func `a moved meeting gives the block back first, then makes room at its new time`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    try desk.plan(desk.globex, monday(14), 60)
    try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11))])

    try desk.makeRoom([roomMeeting("K", monday(11, 15), monday(11, 45))])
    let within = try desk.roomLines()
    let adjustment = try desk.makeRoom([roomMeeting("K", monday(14), monday(14, 30))])

    #expect(within == ["Acme 10:00+75 of 10:00+120 for K", "Acme 11:45+15 of 10:00+120 for K", "Globex 14:00+60"])
    #expect(try desk.roomLines() == ["Acme 10:00+120", "Globex 14:30+30 of 14:00+60 for K"])
    #expect(adjustment?.meetings == [stretch(monday(14), monday(14, 30))])
}

// MARK: - A part that started

@MainActor
@Test func `once a part started, the later parts join from its planned end, and a give-back shows no line`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 120)
    try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11))])
    try desk.engine.start(planned: block, at: monday(10))
    _ = try desk.engine.settle(at: monday(10, 45))

    let adjustment = try desk.makeRoom([], at: monday(10, 45))

    #expect(adjustment == nil)
    #expect(try desk.roomLines() == ["Acme 10:00+30 done", "Acme 10:30+90"])
}

@MainActor
@Test func `parts before a started part only forget, and those after it join from its planned end`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    let first = roomMeeting("K1", monday(10, 30), monday(10, 45))
    try desk.makeRoom([first, roomMeeting("K2", monday(11, 15), monday(11, 30))])
    let middle = try #require(
        try desk.dayPlan(desk.day(), at: monday(10, 45)).blocks.first { $0.plannedStart == monday(10, 45) },
    )
    try desk.engine.start(planned: middle, at: monday(10, 45))

    try desk.makeRoom([first], at: monday(10, 50))

    #expect(try desk.roomLines() == ["Acme 10:00+30", "Acme 10:45+30 running", "Acme 11:15+45"])
}

@MainActor
@Test func `while a part runs and its meeting stays, nothing changes`() throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    try desk.makeRoom([meeting])
    try desk.engine.start(planned: block, at: monday(10))
    let lines = try desk.roomLines()

    #expect(try desk.makeRoom([meeting], at: monday(10, 15)) == nil)
    #expect(try desk.roomLines() == lines)
    #expect(lines == ["Acme 10:00+30 running of 10:00+120 for K", "Acme 11:00+60 of 10:00+120 for K"])
}

// MARK: - Changes by hand

/// A change by hand to the copy, 11:00 to 12:00, of the block O that K cut.
enum HandChange: CaseIterable, Sendable {
    case move
    case length
    case form
    case remove
    case insert

    func apply(to copy: TimeBlock, on desk: Desk) throws {
        let day = desk.roomDay([roomMeeting("K", monday(10, 30), monday(11))])
        switch self {
        case .move:
            try desk.planner.move(copy, to: monday(11, 15), on: day, now: morning)
        case .length:
            try desk.planner.changeLength(of: copy, to: 45, on: day, now: morning)
        case .form:
            var draft = try #require(PlannedBlockDraft(copy))
            draft.workspace = desk.globex
            try desk.planner.change(copy, to: draft, on: day, now: morning)
        case .remove:
            try desk.planner.remove(copy)
        case .insert:
            var draft = PlanDraft(copy)
            draft.workspace = desk.personal
            draft.start = monday(11, 15)
            draft.minutes = 15
            try desk.planner.insert(draft, on: day, now: morning)
        }
    }
}

@MainActor
@Test(arguments: HandChange.allCases)
func `a change by hand to a part makes every part forget, and the meeting going later gives nothing back`(
    change: HandChange,
) throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(10), 120)
    try desk.makeRoom([roomMeeting("K", monday(10, 30), monday(11))])
    let copy = try #require(try desk.dayPlan(desk.day(), at: morning).blocks.last)

    try change.apply(to: copy, on: desk)
    let changed = try desk.roomLines()
    try desk.makeRoom([])

    #expect(block.roomOriginalID == nil)
    #expect(try desk.context.fetch(FetchDescriptor<TimeBlock>()).allSatisfy { $0.roomOriginalID == nil })
    #expect(try desk.roomLines() == changed)
    #expect(changed.first == "Acme 10:00+30")
}

@MainActor
@Test func `a change in a break part's form makes every part forget, so nothing joins back later`() throws {
    let desk = try Desk()
    let lunch = try desk.planBreak(monday(12), 60)
    let meeting = roomMeeting("K", monday(12, 15), monday(12, 30))
    try desk.makeRoom([meeting])
    let part = try #require(try desk.dayPlan(desk.day(), at: morning).breaks.last)
    var draft = PlanDraft(part)
    draft.name = "Walk"

    try desk.planner.change(part, to: draft, on: desk.roomDay([meeting]), now: morning)
    try desk.makeRoom([])

    #expect(lunch.roomOriginalID == nil)
    #expect(part.note == "Walk")
    #expect(try desk.roomLines() == ["Break 12:00+15", "Break 12:30+30"])
}

@MainActor
@Test func `an insert into a part forgets every part, and so does its undo`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    try desk.makeRoom([meeting])
    let copy = try #require(try desk.dayPlan(desk.day(), at: morning).blocks.last)
    var draft = PlanDraft(copy)
    draft.workspace = desk.personal
    draft.start = monday(11, 15)
    draft.minutes = 15
    let insertion = try desk.planner.insert(draft, on: desk.roomDay([meeting]), now: morning)

    try desk.planner.undo(insertion, now: morning)
    try desk.makeRoom([])

    #expect(try desk.roomLines() == ["Acme 10:00+30", "Acme 11:00+60"])
}

// MARK: - Two Macs

@MainActor
@Test func `two Macs' copies of one part over the same time merge into the one whose identifier sorts first`() throws {
    let desk = try Desk()
    try desk.plan(desk.acme, monday(10), 120)
    let meeting = roomMeeting("K", monday(10, 30), monday(11))
    try desk.makeRoom([meeting])
    let copy = try #require(try desk.dayPlan(desk.day(), at: morning).blocks.last)
    let twin = TimeBlock(workspace: desk.acme, plannedStart: copy.plannedStart, plannedMinutes: copy.plannedMinutes)
    desk.context.insert(twin)
    twin.roomOriginalID = copy.roomOriginalID
    twin.roomOriginalStart = copy.roomOriginalStart
    twin.roomOriginalMinutes = copy.roomOriginalMinutes
    twin.roomMeetingKeys = copy.roomMeetingKeys
    try desk.context.save()
    let first = min(copy.id.uuidString, twin.id.uuidString)

    let adjustment = try desk.makeRoom([meeting])

    #expect(adjustment == nil)
    #expect(try desk.roomLines() == ["Acme 10:00+30 of 10:00+120 for K", "Acme 11:00+60 of 10:00+120 for K"])
    let kept = try desk.dayPlan(desk.day(), at: morning).blocks.map(\.id.uuidString)
    #expect(kept.contains(first))
    #expect(try desk.makeRoom([meeting]) == nil)
}
