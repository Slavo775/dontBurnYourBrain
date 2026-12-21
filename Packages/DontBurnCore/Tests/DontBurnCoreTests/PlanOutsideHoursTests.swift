@testable import DontBurnCore
import Foundation
import Testing

// Card #153: a block on Today's timeline outside the working hours, on the
// day of ``Drawing``: Monday 7 December 2026 in Prague at 8:00, the working
// day from 9:00 to 17:00, Acme weekly from 10 to 11 and Globex sync from 14
// to 14:30. Moved out of PlanDrawTests.swift, which keeps to 400 lines.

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

// MARK: - Whole minutes

// Card #219: a block's start and end count as the minute they lie in, as
// Today shows them, so seconds past the minute shown never mark a block
// outside the hours, nor add a row of "Outside hours" to the summary. Read on
// ``Desk``'s Monday with no meetings, planned at 8:00, with the day's hours
// from 9:00 to 17:00, and Acme with its own from 7:00 to 12:00 where said.

/// An hour from `start`.
private func hourFrom(_ start: Date) -> DateInterval {
    DateInterval(start: start, duration: 3600)
}

extension Desk {
    /// Monday with no meetings, Acme with its own hours from 7:00 to 12:00.
    func morningHours() throws -> PlanningDay {
        acme.workingHours = clockHours(7, 12)
        try context.save()
        return try planningDay([])
    }
}

@Test func `a block shown ending at the hours' end is inside them, though it ends seconds past it`() throws {
    let desk = try Desk()
    let day = try desk.morningHours()

    #expect(!day.isOutsideHours(hourFrom(monday(11, 0, second: 23)), of: desk.acme))
    #expect(day.outsideHours(hourFrom(monday(11, 0, second: 23)), of: desk.acme) == nil)
    // The last second still shows 12:00.
    #expect(!day.isOutsideHours(hourFrom(monday(11, 0, second: 59)), of: desk.acme))
    // The form opens on the block as stored, and says nothing either.
    let block = try desk.add(desk.acme, monday(11, 0, second: 23), 60)
    #expect(try desk.planningDay([]).outsideHours(of: PlanDraft(block)) == nil)
}

@Test func `a block shown at the hours' start is inside them, and one shown a minute before is outside`() throws {
    let desk = try Desk()
    let day = try desk.morningHours()

    // Shown 7:00.
    #expect(!day.isOutsideHours(hourFrom(monday(7, 0, second: 40)), of: desk.acme))
    // Shown 6:59: a start rounds down, never to the nearest minute.
    #expect(day.isOutsideHours(hourFrom(monday(6, 59, second: 40)), of: desk.acme))
    #expect(day.outsideHours(hourFrom(monday(6, 59, second: 40)), of: desk.acme)
        == .ownHours(name: "Acme", stretch(monday(7), monday(12))))
}

@Test func `a block shown a minute past the hours' end, or before their start, is still outside them`() throws {
    let desk = try Desk()
    let day = try desk.morningHours()

    #expect(day.isOutsideHours(hourFrom(monday(11, 1)), of: desk.acme))
    #expect(day.isOutsideHours(hourFrom(monday(11, 1, second: 23)), of: desk.acme))
    #expect(day.isOutsideHours(hourFrom(monday(6, 59)), of: desk.acme))
    #expect(day.isOutsideHours(hourFrom(monday(6)), of: desk.acme))
}

@Test func `the day's hours apply in whole minutes to a workspace without its own`() throws {
    let desk = try Desk()
    let day = try desk.morningHours()

    #expect(day.outsideHours(hourFrom(monday(16, 0, second: 23)), of: desk.personal) == nil)
    #expect(day.outsideHours(hourFrom(monday(16, 1, second: 23)), of: desk.personal)
        == .dayHours(stretch(monday(9), monday(17))))
    #expect(day.outsideHours(hourFrom(monday(8, 59, second: 40)), of: desk.personal)
        == .dayHours(stretch(monday(9), monday(17))))
    #expect(day.outsideHours(hourFrom(monday(9, 0, second: 40)), of: nil) == nil)
}

@Test func `the summary counts no outside hours for a block shown ending at the working day's end`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(16, 0, second: 23), 60)

    let summary = try desk.planningDay([]).summary()

    #expect(summary.outsideHours == 0)
    // The block counts in the whole minutes Today shows it in, 16:00 to 17:00.
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
}

@Test func `the summary counts each minute shown outside the working day whole`() throws {
    let desk = try Desk()
    // Shown 16:01 to 17:01.
    try desk.add(desk.globex, monday(16, 1, second: 23), 60)
    let late = try desk.planningDay([]).summary()
    #expect(late.outsideHours == mins(1))

    // Shown 8:59 to 9:59.
    try desk.add(desk.acme, monday(8, 59, second: 40), 60)
    let both = try desk.planningDay([]).summary()
    #expect(both.outsideHours == mins(2))
}
