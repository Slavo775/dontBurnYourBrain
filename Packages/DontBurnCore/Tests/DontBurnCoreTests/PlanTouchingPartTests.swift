@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #220: a part a meeting or an insert cuts from a planned block is kept
// when Today shows it as a full step, 15 whole minutes as
// ``DayPlanner/partMinutes(of:)`` counts them, even when its seconds fall
// short of one. A part that shows as 14 minutes is dropped, and the form
// names 14. Monday 7 December 2026 in Prague, planned at 8:00, with the
// helpers of ``PlanTouchingTests``, ``PlanTouchingRoomTests`` and
// ``PlanInsertTests``.

/// What the form names before Add for a block of Acme from `start` for
/// `minutes` on `day`, as ``cutLine(_:)`` reads it.
private func formCuts(_ desk: Desk, _ start: Date, _ minutes: Int, on day: MeetingDay) throws -> [String] {
    let draft = PlanDraft(
        isBreak: false, start: start, minutes: minutes, workspace: desk.acme, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: "",
    )
    return try PlanningDay(day, workingHours: nineToFive, in: desk.context, now: morning).cuts(of: draft).map(cutLine)
}

/// Whether no planned block or break of `day` in `desk` has something in its way at 8:00.
private func nothingInTheWay(_ desk: Desk, on day: MeetingDay) throws -> Bool {
    let plan = try desk.dayPlan(day, at: morning)
    return (plan.blocks + plan.breaks).allSatisfy { plan.obstacle(for: $0) == nil }
}

// MARK: - Kept as a full step

@MainActor
@Test(arguments: [1, 40, 59])
func `a part a meeting cuts that shows as a full step is kept, and ends in the minute the meeting starts`(
    second: Int,
) throws {
    let desk = try Desk()
    let block = try desk.plan(desk.acme, monday(11, 0, second: second), 60)
    let meeting = roomMeeting("K", monday(11, 15), monday(11, 30))

    let adjustment = try settled(desk, [meeting], "block :\(second)")

    #expect(adjustment?.meetings == [stretch(monday(11, 15), monday(11, 30))])
    #expect(try desk.roomLines() == ["Acme 11:00+15 of 11:00+60 for K", "Acme 11:30+30 of 11:00+60 for K"])
    #expect(block.plannedStart == monday(11, 0, second: second))
    #expect(block.plannedMinutes == 15)
    #expect(block.plannedInterval.end == monday(11, 15, second: second))
}

@MainActor
@Test(arguments: [false, true])
func `a part an insert cuts that shows as a full step is kept, and ends in the minute the new item starts`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    let globex = try desk.add(desk.globex, monday(11, 0, second: 40), 60, on: day)

    #expect(try formCuts(desk, monday(11, 15), 30, on: day) == ["Globex split 11:00–11:15 11:45–12:00 dropped 0+0"])
    try formAdd(desk, desk.acme, monday(11, 15), 30, on: day)

    #expect(try desk.roomLines() == ["Globex 11:00+15", "Acme 11:15+30", "Globex 11:45+15"])
    #expect(globex.plannedStart == monday(11, 0, second: 40))
    #expect(globex.plannedMinutes == 15)
    #expect(globex.plannedInterval.end == monday(11, 15, second: 40))
    #expect(try nothingInTheWay(desk, on: day))
}

// MARK: - Dropped under a step

@MainActor
@Test(arguments: [false, true])
func `a part that shows as 14 minutes is dropped, and the form names 14 minutes`(withCalendar: Bool) throws {
    let day = withCalendar ? farMeeting : noCalendar
    // Before the new item: 11:01:40 to 11:15, 13 min 20 s, which Today shows as 14 minutes.
    let before = try Desk()
    try before.add(before.globex, monday(11, 1, second: 40), 59, on: day)
    // After it: 11:46 to 12:00:40, 14 min 40 s, which Today shows as 14 minutes too.
    let after = try Desk()
    try after.add(after.globex, monday(11, 0, second: 40), 60, on: day)

    #expect(try formCuts(before, monday(11, 15), 30, on: day) == ["Globex shorten - 11:45–12:00 dropped 14+0"])
    #expect(try formCuts(after, monday(11), 46, on: day) == ["Globex replace - - dropped 0+14"])
    try formAdd(before, before.acme, monday(11, 15), 30, on: day)
    try formAdd(after, after.acme, monday(11), 46, on: day)

    #expect(try before.roomLines() == ["Acme 11:15+30", "Globex 11:45+15"])
    #expect(try after.roomLines() == ["Acme 11:00+46"])
}

// MARK: - The sweeps

/// The parts of a Globex block from 11:00 for an hour that stay when
/// 11:`start` to 11:`end` is cut out of it, as ``roomLine(_:)`` reads them,
/// with `middle` between them: each part when it shows as a full step.
private func keptParts(_ start: Int, _ end: Int, around middle: [String] = []) -> [String] {
    (start >= 15 ? ["Globex 11:00+15"] : []) + middle + (end <= 45 ? ["Globex 11:45+15"] : [])
}

/// A block of an hour from 11:00 a few seconds in, a planned block that
/// touches its end, and a meeting from 11:14 or 11:15 to 11:45 or 11:46, each
/// a few seconds in, so each part shows as 14 or 15 minutes. Then the
/// meeting goes.
@Test(arguments: [0, 1, 30, 59])
func `every part a meeting cuts is kept just when it shows as a full step, and nothing is in another's way`(
    block: Int,
) throws {
    let seconds = [0, 30, 59]
    let desk = try Desk()
    for (start, end) in [(14, 45), (15, 45), (14, 46), (15, 46)] {
        for cutStart in seconds {
            for cutEnd in seconds {
                for neighbour in [0, 59] {
                    let note = "block :\(block), meeting 11:\(start):\(cutStart) to 11:\(end):\(cutEnd), "
                        + "neighbour :\(neighbour)"
                    try desk.context.fetch(FetchDescriptor<TimeBlock>()).forEach(desk.context.delete)
                    try desk.context.save()
                    let globex = try desk.plan(desk.globex, monday(11, 0, second: block), 60)
                    try desk.plan(desk.personal, monday(12, 0, second: neighbour), 30)
                    let meeting = roomMeeting(
                        "K", monday(11, start, second: cutStart), monday(11, end, second: cutEnd),
                    )

                    let adjustment = try settled(desk, [meeting], note)

                    #expect(adjustment?.meetings == [stretch(meeting.start, meeting.end)], "\(note)")
                    let parts = keptParts(start, end).map { "\($0) of 11:00+60 for K" }
                    #expect(try desk.plannedLines() == parts + ["Personal 12:00+30"], "\(note)")
                    #expect(try settled(desk, [], note) == nil, "\(note)")
                    #expect(globex.plannedStart == monday(11, 0, second: block), "\(note)")
                    #expect(globex.plannedMinutes == 60, "\(note)")
                    #expect(globex.roomOriginalID == nil, "\(note)")
                }
            }
        }
    }
}

/// A block of an hour from 11:00 a few seconds in, a planned block that
/// touches its end, and an item the form adds from 11:14 or 11:15 to 11:45 or
/// 11:46, with no calendar and with a meeting out of the way. Then the insert
/// is undone.
@MainActor
@Test(arguments: [false, true])
func `every part an insert cuts is kept just when it shows as a full step, and nothing is in another's way`(
    withCalendar: Bool,
) throws {
    let day = withCalendar ? farMeeting : noCalendar
    let desk = try Desk()
    for (start, end) in [(14, 45), (15, 45), (14, 46), (15, 46)] {
        for block in [0, 1, 30, 59] {
            for neighbour in [0, 59] {
                let note = "block :\(block), item 11:\(start) to 11:\(end), neighbour :\(neighbour)"
                try desk.context.fetch(FetchDescriptor<TimeBlock>()).forEach(desk.context.delete)
                try desk.context.save()
                try desk.add(desk.globex, monday(11, 0, second: block), 60, on: day)
                try desk.add(desk.personal, monday(12, 0, second: neighbour), 30, on: day)

                let insertion = try formAdd(desk, desk.acme, monday(11, start), end - start, on: day)

                let lines = keptParts(start, end, around: ["Acme 11:\(start)+\(end - start)"])
                #expect(try desk.roomLines() == lines + ["Personal 12:00+30"], "\(note)")
                #expect(try nothingInTheWay(desk, on: day), "\(note)")
                #expect(try settled(desk, [], note) == nil, "\(note)")

                try desk.planner.undo(insertion, now: morning)

                #expect(try desk.roomLines() == ["Globex 11:00+60", "Personal 12:00+30"], "\(note)")
                let globex = try desk.context.fetch(FetchDescriptor<TimeBlock>()).first { $0.workspace === desk.globex }
                #expect(globex?.plannedStart == monday(11, 0, second: block), "\(note)")
            }
        }
    }
}
