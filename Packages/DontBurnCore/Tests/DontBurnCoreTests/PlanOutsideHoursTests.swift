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
