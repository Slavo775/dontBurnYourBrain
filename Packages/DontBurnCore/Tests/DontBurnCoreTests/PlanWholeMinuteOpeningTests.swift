@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #235: a free gap is offered when Today shows it as a full step, read
// in the whole minutes Today shows and stores. Its room runs from the minute
// its start lies in, or from the next whole minute when that is before now,
// to the minute its end lies in. Its working parts are kept the same way, and
// a click, a drag, the keys and the list start no earlier than its first
// start, see ``PlanningDay/Opening/earliestStart``. Monday 7 December 2026 in
// Prague, planned at 8:00 unless said, with the day's hours from 9:00 to
// 17:00 and no workspace hours of their own.

/// Today's plan of `day` in `desk`, read at `now`.
private func today(_ desk: Desk, _ day: MeetingDay, at now: Date = morning) throws -> PlanningDay {
    try PlanningDay(day, workingHours: nineToFive, in: desk.context, now: now)
}

/// Monday with Acme weekly from `start` to `end` and Globex sync from `next` for half an hour.
private func meetings(_ start: Date, _ end: Date, then next: Date) -> MeetingDay {
    meetingDay([
        calendarEvent("Acme weekly", start, end),
        calendarEvent("Globex sync", next, next + 30 * 60, in: globexProjects),
    ])
}

/// `interval` as `start–end` on Prague's clock, with seconds where it has any.
private func clockSpan(_ interval: DateInterval) -> String {
    "\(listClock(interval.start))–\(listClock(interval.end))"
}

/// Each opening of `day` as ``clockSpan(_:)`` says it.
private func openingLines(_ day: PlanningDay) -> [String] {
    day.openings.map { clockSpan($0.interval) }
}

/// The opening of `day` that ends at `end`.
private func opening(_ day: PlanningDay, endingAt end: Date) throws -> PlanningDay.Opening {
    try #require(day.openings.first { $0.id == end }, "\(openingLines(day))")
}

/// The new item `item` as `start–end`, with ` <n> minutes` when its length was drawn.
private func newLine(_ item: NewPlanItem) -> String {
    "\(listClock(item.start))–\(listClock(item.end))" + (item.minutes.map { " \($0) minutes" } ?? "")
}

/// What a click at `moment` in `opening` chooses and what it adds, each as `start–end`.
@MainActor
private func clickLines(at moment: Date, in opening: PlanningDay.Opening) -> [String] {
    let choice = PlanChoice()
    let item = choice.click(at: moment, in: opening)
    return [choice.selection.map(clockSpan) ?? "-", newLine(item)]
}

/// What ↓ chooses in the opening of `day` that ends at `end`, pressed until
/// it gets there, the selection after each of `intents`, and what Return
/// then opens, each as `start–end`.
@MainActor
private func keyLines(
    _ desk: Desk, _ day: PlanningDay, endingAt end: Date, then intents: [PlanChoice.Intent] = [],
) throws -> [String] {
    let choice = PlanChoice()
    func press(_ intent: PlanChoice.Intent) throws -> PlanChoice.Outcome {
        try choice.press(intent, on: day, planner: desk.planner, now: day.plan.now)
    }
    let index = try #require(PlanChoice.items(of: day).firstIndex(of: .opening(end)))
    for _ in 0 ... index {
        _ = try press(.next)
    }
    var lines = [choice.selection.map(clockSpan) ?? "-"]
    for intent in intents {
        _ = try press(intent)
        lines.append(choice.selection.map(clockSpan) ?? "-")
    }
    guard case let .add(item) = try press(.open) else {
        return lines + ["-"]
    }
    return lines + [newLine(item)]
}

// MARK: - A gap with seconds at its edges

@MainActor
@Test func `a gap from 11:00:40 to 11:15 between two meetings, shown as 11:00–11:15, is offered from 11:00`() throws {
    let desk = try Desk()
    let day = meetings(monday(10), monday(11, 0, second: 40), then: monday(11, 15))
    let plan = try today(desk, day)
    let gap = try opening(plan, endingAt: monday(11, 15))

    #expect(clockSpan(gap.interval) == "11:00:40–11:15")
    #expect(gap.earliestStart == monday(11))
    #expect(gap.workingParts.map(clockSpan) == ["11:00:40–11:15"])
    #expect(clickLines(at: monday(11, 5), in: gap) == ["11:00–11:15", "11:00–11:15"])
    // Add takes the clicked item as the form opens it, cut to the gap.
    let choice = PlanChoice()
    let added = try choice.add(
        plan.draft(for: choice.click(at: monday(11, 5), in: gap)), on: plan, planner: desk.planner, now: morning,
    )
    #expect(itemLine(added.item) == "Acme 11:00+15")
    #expect(!added.changesBlocks)
}

@Test func `a gap from 11:00 to 11:15:40 is offered from 11:00`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(10), monday(11), then: monday(11, 15, second: 40)))
    let gap = try opening(plan, endingAt: monday(11, 15, second: 40))

    #expect(gap.earliestStart == monday(11))
    #expect(gap.workingParts.map(clockSpan) == ["11:00–11:15:40"])
}

@Test(arguments: [
    (monday(11, 1), monday(11, 15)),
    (monday(11, 0, second: 40), monday(11, 14, second: 59)),
    (monday(11, 0, second: 59), monday(11, 14, second: 1)),
])
func `a gap shown as 14 minutes is still not offered, whatever seconds its edges have`(start: Date, end: Date) throws {
    let desk = try Desk()

    let plan = try today(desk, meetings(monday(10), start, then: end))

    #expect(openingLines(plan) == ["8:00–10:00", "\(listClock(end + 30 * 60))–0:00"])
}

// MARK: - Working parts

@Test func `a working part shown as a full step is dashed, from where the gap starts`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(16), monday(16, 45, second: 40), then: monday(23)))
    let gap = try opening(plan, endingAt: monday(23))

    #expect(gap.workingParts.map(clockSpan) == ["16:45:40–17:00"])
    #expect(gap.parts.map { "\(clockSpan($0.interval))\($0.isDashed ? " dashed" : "")" } == [
        "16:45:40–17:00 dashed", "17:00–23:00",
    ])
}

@Test func `a working part shown as 14 minutes is not dashed, while its gap is still offered`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(16), monday(16, 46), then: monday(23)))
    let gap = try opening(plan, endingAt: monday(23))

    #expect(gap.workingParts.isEmpty)
    #expect(gap.parts.map(\.isDashed) == [false])
}

// MARK: - With no calendar

@MainActor
@Test func `with no calendar a gap shown as a full step between a planned block and a break is offered`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(10, 0, second: 40), 60)
    try desk.storedBreak(monday(11, 15), 30)
    try desk.storedBreak(monday(13, 0, second: 40), 60, "Walk")
    try desk.stored(desk.personal, monday(14, 15), 60)
    let plan = try today(desk, noCalendar)

    #expect(openingLines(plan) == ["8:00–10:00:40", "11:00:40–11:15", "11:45–13:00:40", "14:00:40–14:15", "15:15–0:00"])
    let afterBlock = try opening(plan, endingAt: monday(11, 15))
    let afterBreak = try opening(plan, endingAt: monday(14, 15))
    #expect([afterBlock, afterBreak].map(\.earliestStart) == [monday(11), monday(14)])
    #expect([afterBlock, afterBreak].map { $0.workingParts.map(clockSpan) } == [["11:00:40–11:15"], ["14:00:40–14:15"]])

    // A click adds there, and the planned block it touches stays whole.
    let choice = PlanChoice()
    let item = choice.click(at: monday(11, 5), in: afterBlock)
    let added = try choice.add(plan.draft(for: item), on: plan, planner: desk.planner, now: morning)
    #expect(itemLine(added.item) == "Acme 11:00+15")
    #expect(!added.changesBlocks)
}

// MARK: - The keys and the list

@MainActor
@Test func `the keys and the list's add start a gap shown as a full step at its first whole minute`() throws {
    let desk = try Desk()
    let events = [
        calendarEvent("Acme weekly", monday(10), monday(11, 0, second: 40)),
        calendarEvent("Globex sync", monday(11, 15), monday(11, 45), in: globexProjects),
    ]
    let plan = try PlanningDay(desk.day(events), workingHours: nineToFive, in: desk.context, now: morning)
    let list = try plannedList(desk, events, at: morning)

    #expect(try keyLines(desk, plan, endingAt: monday(11, 15)) == ["11:00–11:15", "11:00–11:15"])
    #expect(try intentLines(list, on: "11:00:40–11:15 free") == [
        "add block 11:00–11:15", "add break 11:00–11:15", "none",
    ])
}

// MARK: - A gap that starts at now

@MainActor
@Test func `a gap from now counts from the next whole minute, so it needs a full step after that minute`() throws {
    let desk = try Desk()
    let now = monday(11, 0, second: 40)

    let tooShort = try today(desk, meetings(monday(12), monday(12, 30), then: monday(11, 15)), at: now)
    #expect(tooShort.openings.first { $0.id == monday(11, 15) } == nil)

    let day = meetings(monday(12), monday(12, 30), then: monday(11, 16))
    let plan = try today(desk, day, at: now)
    let gap = try opening(plan, endingAt: monday(11, 16))
    #expect(clockSpan(gap.interval) == "11:00:40–11:16")
    #expect(gap.earliestStart == monday(11, 1))
    #expect(gap.workingParts.map(clockSpan) == ["11:00:40–11:16"])
    #expect(clickLines(at: monday(11, 5), in: gap) == ["11:01–11:16", "11:01–11:16"])
    #expect(try keyLines(desk, plan, endingAt: monday(11, 16)) == ["11:01–11:16", "11:01–11:16"])
}

@Test func `a gap from now on a whole minute counts from that minute`() throws {
    let desk = try Desk()

    let plan = try today(desk, meetings(monday(12), monday(12, 30), then: monday(11, 15)), at: monday(11))

    #expect(try opening(plan, endingAt: monday(11, 15)).earliestStart == monday(11))
}

@Test(arguments: [(monday(11, 16), monday(11, 1)), (monday(12), monday(11, 15))])
func `after a running block that ends a few seconds after now, an item starts at the next whole minute or quarter`(
    meeting: Date, start: Date,
) throws {
    let desk = try Desk()
    try desk.engine.start(desk.globex, minutes: 60, at: monday(10, 0, second: 23))
    let now = monday(11, 0, second: 10)

    let plan = try today(desk, meetings(monday(13), monday(13, 30), then: meeting), at: now)
    let gap = try opening(plan, endingAt: meeting)

    #expect(listClock(gap.interval.start) == "11:00:23")
    #expect(gap.earliestStart == start)
}

@Test func `a gap from now to midnight is offered only while a full step is left after the next whole minute`() throws {
    let desk = try Desk()

    #expect(try today(desk, noCalendar, at: monday(23, 45)).openings.map(\.earliestStart) == [monday(23, 45)])
    #expect(try today(desk, noCalendar, at: monday(23, 45, second: 1)).openings.isEmpty)
    #expect(try today(desk, noCalendar, at: monday(23, 59, second: 59)).openings.isEmpty)
    // A day that is over has no opening.
    #expect(try today(desk, noCalendar, at: tuesday(9)).openings.isEmpty)
}

// MARK: - A start a few seconds into its minute

@MainActor
@Test func `after a running block that ends at 9:00:07, a click and a drag start at 9:00, and Add takes it`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, at: monday(8, 0, second: 7))
    let now = monday(8, 30)
    let plan = try today(desk, meetings(monday(10), monday(11), then: monday(14)), at: now)
    let gap = try opening(plan, endingAt: monday(10))

    #expect(clockSpan(gap.interval) == "9:00:07–10:00")
    #expect(gap.earliestStart == monday(9))
    #expect(clickLines(at: monday(9), in: gap) == ["9:00–9:15", "9:00–10:00"])
    #expect(clockSpan(gap.span(from: monday(9, 30), to: monday(9))) == "9:00–9:45")
    #expect(try keyLines(desk, plan, endingAt: monday(10)) == ["9:00–9:15", "9:00–10:00"])

    let choice = PlanChoice()
    let item = choice.click(at: monday(9), in: gap)
    let added = try choice.add(plan.draft(for: item), on: plan, planner: desk.planner, now: now)
    #expect(itemLine(added.item) == "Acme 9:00+60")
}

@Test func `a drag over a planned block reaches back to the minute the meeting before it ends in`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(10, 30), 30)
    let plan = try today(desk, meetings(monday(9), monday(10, 0, second: 40), then: monday(11, 15)))
    let gap = try opening(plan, endingAt: monday(11, 15))

    #expect(clockSpan(gap.reach) == "10:00:40–11:15")
    #expect(clockSpan(gap.span(from: monday(11, 10), to: monday(10))) == "10:00–11:15")
}

// MARK: - The end of the room

@MainActor
@Test func `a click near the end of a gap whose end has seconds chooses whole minutes, and Add starts on one`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(10), monday(11, 7, second: 40), then: monday(11, 22, second: 10)))
    let gap = try opening(plan, endingAt: monday(11, 22, second: 10))

    #expect(clickLines(at: monday(11, 18), in: gap) == ["11:07–11:22", "11:07–11:22:10"])
    let choice = PlanChoice()
    let added = try choice.add(
        plan.draft(for: choice.click(at: monday(11, 18), in: gap)), on: plan, planner: desk.planner, now: morning,
    )
    #expect(itemLine(added.item) == "Acme 11:07+15")
    #expect(added.item.plannedStart == monday(11, 7))

    let other = try Desk()
    let late = try today(other, meetings(monday(10), monday(11, 0, second: 50), then: monday(11, 15, second: 30)))
    let short = try opening(late, endingAt: monday(11, 15, second: 30))
    #expect(clickLines(at: monday(11, 15, second: 10), in: short) == ["11:00–11:15", "11:00–11:15:30"])
}

@MainActor
@Test func `a click or a drag in a gap that ends a few seconds into a minute stops at that minute`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(10), monday(11), then: monday(11, 20, second: 40)))
    let gap = try opening(plan, endingAt: monday(11, 20, second: 40))

    #expect(clickLines(at: monday(11, 16), in: gap) == ["11:05–11:20", "11:05–11:20:40"])
    #expect(clockSpan(gap.span(from: monday(11), to: monday(11, 30))) == "11:00–11:20")
    #expect(newLine(PlanChoice().draw(from: monday(11), to: monday(11, 30), in: gap)) == "11:00–11:20:40 20 minutes")
}

@Test func `a drag over a planned block stops at the minute the meeting after it starts in`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(11, 20), 20)
    let plan = try today(desk, meetings(monday(10), monday(11), then: monday(11, 50, second: 40)))
    let gap = try opening(plan, endingAt: monday(11, 20))

    #expect(clockSpan(gap.reach) == "11:00–11:50:40")
    #expect(clockSpan(gap.span(from: monday(11), to: monday(12, 30))) == "11:00–11:50")
}

@MainActor
@Test func `the keys keep the selection in a gap's room, so ⌥↓ and ⇧↓ stop at the minute its end lies in`() throws {
    let desk = try Desk()
    let plan = try today(desk, meetings(monday(10), monday(11), then: monday(11, 20, second: 40)))
    let end = monday(11, 20, second: 40)

    #expect(try keyLines(desk, plan, endingAt: end, then: [.moveLater]) == [
        "11:00–11:15", "11:05–11:20", "11:05–11:20:40",
    ])
    #expect(try keyLines(desk, plan, endingAt: end, then: [.longer, .longer]) == [
        "11:00–11:15", "11:00–11:20", "11:00–11:20", "11:00–11:20:40 20 minutes",
    ])
}
