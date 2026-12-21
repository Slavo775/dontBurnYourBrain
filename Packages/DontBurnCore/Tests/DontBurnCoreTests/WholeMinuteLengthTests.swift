@testable import DontBurnCore
import Foundation
import Testing

// Card #231: a length Today shows for the plan agrees with the times it shows
// next to it. A free stretch lasts from the minute its start lies in to the
// minute its end lies in, and the summary reads each planned block and break
// in those whole minutes, so the seconds a planned time is stored with never
// take a minute off. Monday 7 December 2026 in Prague, the working day from
// 9:00 to 17:00, planned at 8:00 unless said.

/// The length of `stretch` between the times Today shows for it.
private func shownLength(_ start: Date, _ end: Date) -> TimeInterval {
    stretch(start, end).inWholeMinutes.duration
}

// MARK: - Free stretches

@Test func `a free stretch from 9:00:23 to 9:30 lasts the 30 minutes its times show`() throws {
    #expect(shownLength(monday(9, 0, second: 23), monday(9, 30)) == mins(30))

    // As Today gets it after a block stored as ending at 9:00:23, before a meeting at 9:30.
    let desk = try Desk()
    try desk.stored(desk.acme, monday(8, 0, second: 23), 60)
    let day = try desk.planningDay([calendarEvent("Acme review", monday(9, 30), monday(10, 30))])
    let opening = try #require(day.openings.first { $0.interval.start == monday(9, 0, second: 23) })

    #expect(opening.interval.end == monday(9, 30))
    #expect(opening.interval.inWholeMinutes.duration == mins(30))
    #expect(opening.workingParts.map(\.inWholeMinutes.duration) == [mins(30)])
}

@Test func `a free stretch's length rounds both ends down to their minute, never to the nearest`() {
    #expect(shownLength(monday(9), monday(9, 30, second: 40)) == mins(30))
    #expect(shownLength(monday(9, 0, second: 59), monday(9, 30, second: 59)) == mins(30))
    #expect(shownLength(monday(10, 17, second: 45), monday(11)) == mins(43))
    // Within one minute it is empty, and its end is never before its start.
    #expect(shownLength(monday(9, 0, second: 10), monday(9, 0, second: 50)) == 0)
}

// MARK: - The summary

@Test func `a block shown 16:00 to 17:00 at the day's end counts a whole hour in its row and the total`() throws {
    let desk = try Desk()
    let before = try desk.planningDay().summary()
    try desk.stored(desk.globex, monday(16, 0, second: 23), 60)

    let summary = try desk.planningDay().summary()

    #expect(summary.workspaces.map(\.workspace.name) == ["Globex"])
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
    #expect(summary.planned - before.planned == mins(60))
    #expect(summary.outsideHours == 0)
}

@Test func `a block shown 10:00 to 10:30 counts 30 minutes, whether the day's end or the next block cuts it`() throws {
    let cutByHours = try Desk()
    try cutByHours.stored(cutByHours.acme, monday(10, 0, second: 23), 30)
    let hoursEnd = try cutByHours.planningDay([], hours: WorkingHours(start: 9 * 60, end: 10 * 60 + 30)).summary()
    #expect(hoursEnd.workspaces.map(\.planned) == [mins(30)])
    #expect(hoursEnd.planned == mins(30))

    let cutByNext = try Desk()
    try cutByNext.stored(cutByNext.acme, monday(10, 0, second: 23), 30)
    try cutByNext.stored(cutByNext.acme, monday(10, 30), 30)
    let touching = try cutByNext.planningDay([]).summary()
    #expect(touching.workspaces.map(\.planned) == [mins(60)])
    #expect(touching.planned == mins(60))
}

@Test func `breaks shown on whole minutes count whole on Breaks and in the total`() throws {
    let touching = try Desk()
    try touching.storedBreak(monday(12, 0, second: 23), 15)
    try touching.storedBreak(monday(12, 15), 15, "Walk")
    let twoBreaks = try touching.planningDay([]).summary()
    #expect(twoBreaks.breaks == mins(30))
    #expect(twoBreaks.planned == mins(30))

    let atHoursEnd = try Desk()
    try atHoursEnd.storedBreak(monday(16, 45, second: 23), 15)
    let lateBreak = try atHoursEnd.planningDay([]).summary()
    #expect(lateBreak.breaks == mins(15))
    #expect(lateBreak.planned == mins(15))

    let atMidnight = try Desk()
    try atMidnight.storedBreak(monday(23, 45, second: 23), 15, "Walk")
    let lastBreak = try atMidnight.planningDay([]).summary()
    #expect(lastBreak.breaks == mins(15))
    #expect(lastBreak.planned == 0)
}

@Test func `items on whole minutes count exactly their stored time, as before`() throws {
    let whole = stretch(monday(9), monday(10))
    #expect(whole.inWholeMinutes == whole)

    let desk = try Desk()
    try desk.stored(desk.acme, monday(9), 60)
    try desk.storedBreak(monday(12), 30)
    try desk.stored(desk.globex, monday(16), 60)
    let day = try desk.planningDay([])
    let summary = try day.summary()

    #expect(summary.workspaces.map(\.planned) == [mins(60), mins(60)])
    #expect(summary.breaks == mins(30))
    #expect(summary.planned == mins(150))
    #expect(summary.outsideHours == 0)
    let free = day.openings.map(\.interval).filter { $0.start >= monday(10) && $0.end <= monday(16) }
    #expect(free == [stretch(monday(10), monday(12)), stretch(monday(12, 30), monday(16))])
    #expect(free.map(\.inWholeMinutes.duration) == free.map(\.duration))
}

// MARK: - When this part is missing

@Test func `a day with nothing planned, on the standard hours, keeps its free stretches and summary`() throws {
    let desk = try Desk()
    let now = monday(9, 10, second: 23)

    let day = try desk.planningDay(hours: .standard, at: now)
    let summary = try day.summary()

    #expect(day.openings.map(\.interval) == [
        stretch(now, monday(10)), stretch(monday(11), monday(14)),
        stretch(monday(14, 30), MeetingDay.bounds(ofDayContaining: now, in: prague).end),
    ])
    #expect(summary.target == mins(480))
    // Acme weekly 10–11 and Globex sync 14–14:30 alone.
    #expect(summary.planned == mins(90))
    #expect(summary.workspaces.isEmpty)
    #expect(summary.breaks == 0)
    #expect(summary.outsideHours == 0)
    // "No plan yet" counts from now on, seconds included.
    #expect(summary.unplanned == mins(380) - 23)
}
