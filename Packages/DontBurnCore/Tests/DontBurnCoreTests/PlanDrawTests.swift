@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: drawing a new item on Today's timeline, by a drag, a click, the
// keys or VoiceOver, and the form it opens with. Monday 7 December 2026 in
// Prague at 8:00, the working day from 9:00 to 17:00, Acme weekly from 10 to
// 11 and Globex sync from 14 to 14:30, so the free stretches are 8:00–10:00,
// 11:00–14:00 and 14:30 to midnight, each known by its end. Acme's default
// length is 60 minutes, Globex's 45 and Personal's 25.

private let drawMeetings = [
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects),
]

@MainActor
private struct Drawing {
    let desk: Desk
    let choice = PlanChoice()
    var now = morning

    init() throws {
        desk = try Desk()
    }

    /// The day as Today reads it again after each change, with `events` in the desk's calendars.
    func day(_ events: [CalendarEvent] = drawMeetings) throws -> PlanningDay {
        try PlanningDay(desk.day(events), workingHours: nineToFive, in: desk.context, now: now)
    }

    /// The opening of ``day(_:)`` that ends at `end`.
    func opening(endingAt end: Date) throws -> PlanningDay.Opening {
        try #require(try day().openings.first { $0.interval.end == end })
    }

    @discardableResult
    func press(_ intent: PlanChoice.Intent) throws -> PlanChoice.Outcome {
        try choice.press(intent, on: day(), planner: desk.planner, now: now)
    }

    /// Presses `intent` `count` times.
    func press(_ intent: PlanChoice.Intent, times count: Int) throws {
        for _ in 0 ..< count {
            try press(intent)
        }
    }

    /// Adds `item` as its form opens it, unchanged, as Add does.
    func add(_ item: NewPlanItem) throws {
        let day = try day()
        try choice.add(day.draft(for: item), on: day, planner: desk.planner, now: now)
    }

    /// The selection as `start–end` on Prague's clock, or `nil`.
    var selection: String? {
        choice.selection.map { "\(clockTime($0.start))–\(clockTime($0.end))" }
    }
}

private func clockTime(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

/// `span` as `start–end` on Prague's clock.
private func spanLine(_ span: DateInterval) -> String {
    "\(clockTime(span.start))–\(clockTime(span.end))"
}

/// The new item whose form `outcome` opens, or `nil`.
private func added(_ outcome: PlanChoice.Outcome) -> NewPlanItem? {
    if case let .add(item) = outcome {
        item
    } else {
        nil
    }
}

/// `draft` as `Block Acme 11:00+60` or `Break - 11:00+60`.
private func draftLine(_ draft: PlanDraft) -> String {
    let what = draft.isBreak ? "Break" : "Block"
    return "\(what) \(draft.workspace?.name ?? "-") \(clockTime(draft.start))+\(draft.minutes)"
}

// MARK: - A drag

@MainActor
@Test func `a drag draws quarter hours from the press, down or up, and a still press takes its own`() throws {
    let opening = try Drawing().opening(endingAt: monday(14))

    #expect(spanLine(opening.span(from: monday(11, 20), to: monday(11, 20))) == "11:15–11:30")
    #expect(spanLine(opening.span(from: monday(11, 20), to: monday(11, 22))) == "11:15–11:30")
    // Down: to the quarter hour nearest the pointer.
    #expect(spanLine(opening.span(from: monday(11, 20), to: monday(12, 40))) == "11:15–12:45")
    #expect(spanLine(opening.span(from: monday(11, 20), to: monday(12, 37))) == "11:15–12:30")
    // Up: from the pointer's nearest quarter hour to the end of the pressed one.
    #expect(spanLine(opening.span(from: monday(12, 10), to: monday(11, 10))) == "11:15–12:15")
    #expect(spanLine(opening.span(from: monday(12, 10), to: monday(12, 5))) == "12:00–12:15")
}

@MainActor
@Test func `a drag that runs into a meeting stops at its edge, either way`() throws {
    let opening = try Drawing().opening(endingAt: monday(14))

    // Down into Globex sync at 14:00.
    #expect(spanLine(opening.span(from: monday(13, 20), to: monday(15))) == "13:15–14:00")
    // Up into Acme weekly, which ends at 11:00.
    #expect(spanLine(opening.span(from: monday(11, 40), to: monday(10, 20))) == "11:00–11:45")
    // At the very end, still a quarter hour long.
    #expect(spanLine(opening.span(from: monday(13, 59), to: monday(14, 20))) == "13:45–14:00")
    #expect(spanLine(opening.span(from: monday(13, 59), to: monday(13, 50))) == "13:45–14:00")
}

@MainActor
@Test func `a drag passes over a planned block and stops at a planned break and the running block next to it`() throws {
    var drawing = try Drawing()
    try drawing.desk.add(drawing.desk.acme, monday(12), 30)
    try drawing.desk.addBreak(monday(13), 30)
    try drawing.desk.engine.start(drawing.desk.globex, minutes: 60, at: monday(9, 50))
    drawing.now = monday(9, 50)
    let day = try drawing.day([])

    // The running block takes 9:50–10:50.
    #expect(day.openings.map { spanLine($0.interval) } == ["10:50–12:00", "12:30–13:00", "13:30–0:00"])
    #expect(spanLine(day.openings[0].span(from: monday(11, 30), to: monday(10))) == "11:00–11:45")
    // Over the planned Acme block at 12:00–12:30, up to the planned break at 13:00.
    #expect(spanLine(day.openings[0].span(from: monday(11, 30), to: monday(13))) == "11:30–13:00")
    #expect(spanLine(day.openings[1].span(from: monday(12, 40), to: monday(13, 30))) == "12:30–13:00")
    #expect(spanLine(day.openings[2].span(from: monday(13, 40), to: monday(13))) == "13:30–13:45")
}

@MainActor
@Test func `a drag never reaches before the next quarter hour after now`() throws {
    var drawing = try Drawing()
    drawing.now = monday(11, 5)
    let opening = try drawing.opening(endingAt: monday(14))

    #expect(opening.earliestStart == monday(11, 15))
    #expect(spanLine(opening.span(from: monday(11, 6), to: monday(11, 6))) == "11:15–11:30")
    #expect(spanLine(opening.span(from: monday(12), to: monday(10))) == "11:15–12:15")
}

// MARK: - A click, a drag and VoiceOver choose the same way

@MainActor
@Test func `a click opens a new item of the default length at the quarter hour it hit, and chooses it`() throws {
    let drawing = try Drawing()
    let opening = try drawing.opening(endingAt: monday(14))

    let item = drawing.choice.click(at: monday(12, 20), in: opening)

    #expect(item == NewPlanItem(start: monday(12, 15), minutes: nil, end: monday(14)))
    #expect(drawing.choice.item == .opening(monday(14)))
    #expect(drawing.selection == "12:15–12:30")
    #expect(try draftLine(drawing.day().draft(for: item)) == "Block Acme 12:15+60")
}

@MainActor
@Test func `a drag opens a new item of the length drawn, and the selection shows what it drew`() throws {
    let drawing = try Drawing()
    let opening = try drawing.opening(endingAt: monday(14))

    let item = drawing.choice.draw(from: monday(11, 5), to: monday(12, 31), in: opening)

    #expect(item == NewPlanItem(start: monday(11), minutes: 90, end: monday(14)))
    #expect(drawing.selection == "11:00–12:30")
    #expect(try draftLine(drawing.day().draft(for: item)) == "Block Acme 11:00+90")
    // Return then opens the same item again.
    #expect(try added(drawing.press(.open)) == item)
}

@MainActor
@Test func `a VoiceOver action adds a block or a break at the stretch's earliest start`() throws {
    let drawing = try Drawing()
    let opening = try drawing.opening(endingAt: monday(14))

    let block = drawing.choice.ask(opening, isBreak: false)
    let pause = drawing.choice.ask(opening, isBreak: true)

    #expect(block == NewPlanItem(start: monday(11), minutes: nil, end: monday(14)))
    #expect(pause.isBreak)
    #expect(pause.start == monday(11))
    #expect(drawing.selection == "11:00–11:15")
    #expect(try draftLine(drawing.day().draft(for: pause)) == "Break Acme 11:00+30")
}

// MARK: - The keys draw too

@MainActor
@Test func `the keys draw ninety minutes from now and Return opens the form with that length`() throws {
    let drawing = try Drawing()

    try drawing.press(.next)
    #expect(drawing.choice.item == .opening(monday(10)))
    #expect(drawing.selection == "8:00–8:15")
    try drawing.press(.longer, times: 5)
    #expect(drawing.selection == "8:00–9:30")
    let item = try #require(try added(drawing.press(.open)))

    #expect(item == NewPlanItem(start: morning, minutes: 90, end: monday(10)))
    try drawing.add(item)
    #expect(try blockLines(drawing.day().plan.blocks) == ["Acme 8:00+90"])
}

@MainActor
@Test func `the selection stretches and moves inside its stretch, never shorter than a quarter hour`() throws {
    let drawing = try Drawing()
    try drawing.press(.next)

    try drawing.press(.shorter)
    #expect(drawing.selection == "8:00–8:15")
    try drawing.press(.longer, times: 12)
    #expect(drawing.selection == "8:00–10:00")
    try drawing.press(.moveLater)
    #expect(drawing.selection == "8:00–10:00")
    try drawing.press(.shorter, times: 2)
    #expect(drawing.selection == "8:00–9:30")
    try drawing.press(.moveLater, times: 5)
    #expect(drawing.selection == "8:30–10:00")
    try drawing.press(.moveEarlier, times: 5)
    #expect(drawing.selection == "8:00–9:30")
    // Delete has nothing to remove on free time.
    guard case .ignored = try drawing.press(.remove) else {
        Issue.record("Delete on free time did something")
        return
    }
    #expect(drawing.selection == "8:00–9:30")
}

@MainActor
@Test func `a selection only moved opens the default length, and once stretched its own length`() throws {
    let drawing = try Drawing()
    try drawing.press(.next)
    try drawing.press(.moveLater, times: 4)
    #expect(drawing.selection == "9:00–9:15")

    #expect(try added(drawing.press(.open)) == NewPlanItem(start: monday(9), minutes: nil, end: monday(10)))
    try drawing.press(.shorter)
    #expect(try added(drawing.press(.open)) == NewPlanItem(start: monday(9), minutes: 15, end: monday(10)))
}

@MainActor
@Test func `the arrow keys go through breaks too, and the keys move, stretch and remove a break`() throws {
    let drawing = try Drawing()
    let lunch = try drawing.desk.addBreak(monday(12), 60)
    try drawing.desk.add(drawing.desk.acme, monday(15), 45)

    var chosen: [PlanChoice.Item?] = []
    for _ in 0 ..< 7 {
        try drawing.press(.next)
        chosen.append(drawing.choice.item)
    }
    #expect(chosen.count == 7)
    #expect(chosen[2] == .plannedBreak(lunch.id))
    let kinds = chosen.map { item -> String in
        if case .opening = item {
            return "free"
        }
        return "item"
    }
    #expect(kinds == ["free", "free", "item", "free", "free", "item", "free"])

    try drawing.press(.previous, times: 4)
    #expect(drawing.choice.item == .plannedBreak(lunch.id))
    guard case .planned = try drawing.press(.moveLater) else {
        Issue.record("⌥↓ on a break changed no plan")
        return
    }
    try drawing.press(.longer)
    #expect(breakLine(lunch) == "Lunch 12:15+75")
    try drawing.press(.shorter, times: 2)
    try drawing.press(.moveEarlier)
    #expect(breakLine(lunch) == "Lunch 12:00+45")
    guard case let .edit(.plannedBreak(opened)) = try drawing.press(.open) else {
        Issue.record("Return on a break opens no form")
        return
    }
    #expect(opened.id == lunch.id)
    try drawing.press(.remove)
    #expect(drawing.choice.item == nil)
    #expect(try drawing.desk.storedBreaks().isEmpty)
}

@MainActor
@Test func `a break moved by the keys into a meeting is refused, stays as it was and stays chosen`() throws {
    let drawing = try Drawing()
    let walk = try drawing.desk.addBreak(monday(11), 30, "Walk")
    try drawing.press(.next, times: 2)
    #expect(drawing.choice.item == .plannedBreak(walk.id))

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try drawing.press(.moveEarlier)
    }
    #expect(breakLine(walk) == "Walk 11:00+30")
    #expect(drawing.choice.item == .plannedBreak(walk.id))
}

@MainActor
@Test func `a break added from its form is chosen, so the next keys change it`() throws {
    let drawing = try Drawing()
    let opening = try drawing.opening(endingAt: monday(14))
    var draft = try drawing.day().draft(for: drawing.choice.ask(opening, isBreak: true))
    draft.name = "Lunch"

    try drawing.choice.add(draft, on: drawing.day(), planner: drawing.desk.planner, now: morning)
    let lunch = try #require(try drawing.desk.storedBreaks().first)
    try drawing.press(.longer)

    #expect(drawing.choice.item == .plannedBreak(lunch.id))
    #expect(breakLine(lunch) == "Lunch 11:00+45")
    #expect(try drawing.day().plan.blocks.isEmpty)
}

// MARK: - What the form opens with

@MainActor
@Test func `the form opens on the first workspace not off at the start, with its length cut to the free time`() throws {
    let drawing = try Drawing()
    let day = try drawing.day()

    #expect(draftLine(day.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(14))))
        == "Block Acme 11:00+60")
    #expect(draftLine(day.draft(for: NewPlanItem(start: monday(13, 30), minutes: nil, end: monday(14))))
        == "Block Acme 13:30+30")
    #expect(draftLine(day.draft(for: NewPlanItem(start: monday(11), minutes: 150, end: monday(14))))
        == "Block Acme 11:00+150")
    let draft = day.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(14)))
    #expect(draft.project == nil)
    #expect(draft.issue == nil)
    #expect(draft.rhythm == .workspaceDefault)
    #expect(draft.name.isEmpty)

    // Acme off from 10:45 to 12:00: Globex is first, at its own default.
    let acmeLate = outOfOffice(monday(10, 45), monday(12), key: "acme-late")
    let off = try drawing.day(drawMeetings + [acmeLate])
    #expect(draftLine(off.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(14))))
        == "Block Globex 11:00+45")
    // Off from 11:30: Acme is first, cut to its time off.
    let acmeLunch = outOfOffice(monday(11, 30), monday(13), key: "acme-lunch")
    let later = try drawing.day(drawMeetings + [acmeLunch])
    #expect(draftLine(later.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(14))))
        == "Block Acme 11:00+30")
}

@MainActor
@Test func `with every workspace off the form opens on the first, and with no workspace as a break`() throws {
    let drawing = try Drawing()
    try drawing.desk.timeOff.takeDayOff(monday(9), in: prague, for: nil)
    #expect(try draftLine(drawing.day().draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(14))))
        == "Block Acme 11:00+60")

    let empty = try ModelContext(ModelStore.inMemory())
    let day = try PlanningDay(meetingDay(drawMeetings), workingHours: nineToFive, in: empty, now: morning)
    let draft = day.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: monday(11, 20)))

    #expect(day.workspaces.isEmpty)
    // A break's 30 minutes, cut to the 20 the free time leaves.
    #expect(draftLine(draft) == "Break - 11:00+20")
    #expect(day.openings.map { spanLine($0.interval) } == ["8:00–10:00", "11:00–14:00", "14:30–0:00"])
    #expect(day.openings.map(\.workingParts.count) == [1, 1, 1])
    // A break needs no workspace.
    try DayPlanner(context: empty).add(draft, on: day.plan.day, now: morning)
    #expect(try plannedBreaks(empty).map(breakLine) == ["- 11:00+20"])
}

// MARK: - Outside the working hours

@MainActor
@Test func `a block partly or wholly outside the working hours is outside, and one inside them is not`() throws {
    let day = try Drawing().day()

    #expect(!day.isOutsideHours(stretch(monday(9), monday(10)), of: nil))
    #expect(!day.isOutsideHours(stretch(monday(16), monday(17)), of: nil))
    #expect(!day.isOutsideHours(stretch(monday(9), monday(17)), of: nil))
    #expect(day.isOutsideHours(stretch(monday(8, 45), monday(9, 15)), of: nil))
    #expect(day.isOutsideHours(stretch(monday(16, 30), monday(17, 30)), of: nil))
    #expect(day.isOutsideHours(stretch(monday(19), monday(20)), of: nil))
    #expect(day.hours(for: nil) == nineToFive)
}

@MainActor
@Test func `a block is added, moved and stretched outside the working hours, and nothing refuses it`() throws {
    let drawing = try Drawing()
    let opening = try drawing.opening(endingAt: MeetingDay.bounds(ofDayContaining: monday(12), in: prague).end)
    let item = drawing.choice.click(at: monday(19), in: opening)
    try drawing.add(item)
    let evening = try #require(try drawing.day().plan.blocks.first)

    try drawing.press(.moveLater)
    try drawing.press(.longer)
    try drawing.press(.moveEarlier, times: 2)

    #expect(blockLine(evening) == "Acme 18:45+75")
    #expect(try drawing.day().isOutsideHours(PlannedItem.block(evening).plannedInterval, of: evening.workspace))
    // Early in the morning too.
    try drawing.desk.add(drawing.desk.globex, monday(8), 45)
    #expect(try blockLines(drawing.day().plan.blocks) == ["Globex 8:00+45", "Acme 18:45+75"])
}
