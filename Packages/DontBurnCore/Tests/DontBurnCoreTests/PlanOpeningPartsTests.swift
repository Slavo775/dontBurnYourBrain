@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #181: the parts of a free stretch as Today draws it, which VoiceOver
// reads in order, and whether it ends at the day's end, which reads as "the
// end of the day". Read in Prague on Monday 7 December 2026 unless a test says
// otherwise, on the sample workspaces of ``Desk`` with no meetings.

/// Each part of `opening` as `start–end dashed` or `start–end plain`, on
/// Prague's clock, with `, ends the day` on a part that ends the day. The
/// next midnight reads `24:00`.
private func partsLines(_ opening: PlanningDay.Opening) -> [String] {
    opening.parts.map { part in
        let kind = part.isDashed ? "dashed" : "plain"
        return "\(partsLine(part.interval)) \(kind)\(part.endsTheDay ? ", ends the day" : "")"
    }
}

private func partsLine(_ interval: DateInterval) -> String {
    let end = partsClock(interval.end)
    return "\(partsClock(interval.start))–\(end == "0:00" ? "24:00" : end)"
}

private func partsClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

/// The planning day of Monday with no meetings, read at `now`.
private func emptyMonday(_ desk: Desk, at now: Date, hours: WorkingHours = nineToFive) throws -> PlanningDay {
    try PlanningDay(desk.day(), workingHours: hours, in: desk.context, now: now)
}

/// The one opening of `day`.
private func onlyOpening(_ day: PlanningDay) throws -> PlanningDay.Opening {
    try #require(day.openings.count == 1)
    return try #require(day.openings.first)
}

/// The rules every opening's parts keep: they cover its interval in order,
/// with no gap, no overlap and no empty part, and only the last part can end
/// the day, exactly when the opening does.
private func expectWhole(_ opening: PlanningDay.Opening) {
    let parts = opening.parts
    #expect(parts.first?.interval.start == opening.interval.start)
    #expect(parts.last?.interval.end == opening.interval.end)
    #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.interval.end == $1.interval.start })
    #expect(parts.allSatisfy { $0.interval.duration > 0 })
    #expect(parts.dropLast().allSatisfy { !$0.endsTheDay })
    #expect(parts.last?.endsTheDay == opening.endsTheDay)
    #expect(parts.filter(\.isDashed).map(\.interval) == opening.workingParts)
}

// MARK: - Today and a later day

@Test func `today at 16:45 the stretch is 15 dashed minutes, then plain time to the end of the day`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    let opening = try onlyOpening(emptyMonday(desk, at: monday(16, 45)))

    #expect(partsLine(opening.interval) == "16:45–24:00")
    #expect(opening.endsTheDay)
    #expect(partsLines(opening) == ["16:45–17:00 dashed", "17:00–24:00 plain, ends the day"])
    expectWhole(opening)
}

@Test func `a later day with no plan is plain, then the working day dashed, then plain to its end`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    // Sunday afternoon, Today moved on to Monday.
    let opening = try onlyOpening(emptyMonday(desk, at: local(12, 6, 16, 45)))

    // It starts at Monday's midnight, which reads 0:00: only an end at the day's end changes.
    #expect(opening.interval.start == monday(0))
    #expect(opening.endsTheDay)
    #expect(partsLines(opening) == [
        "0:00–7:00 plain", "7:00–17:00 dashed", "17:00–24:00 plain, ends the day",
    ])
    expectWhole(opening)
}

@Test func `with no calendar the later day is one stretch with the same parts`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let noCalendar = MeetingDay(monday(12), in: prague, events: [], choices: CalendarChoices([]))

    let day = try PlanningDay(noCalendar, workingHours: nineToFive, in: desk.context, now: local(12, 6, 16, 45))
    let opening = try onlyOpening(day)

    #expect(partsLine(opening.interval) == "0:00–24:00")
    #expect(opening.endsTheDay)
    #expect(partsLines(opening) == [
        "0:00–7:00 plain", "7:00–17:00 dashed", "17:00–24:00 plain, ends the day",
    ])
    expectWhole(opening)
}

// MARK: - Wholly outside or inside the working time

@Test func `a stretch wholly outside the working time is one plain part that ends the day`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    let opening = try onlyOpening(emptyMonday(desk, at: monday(17, 30)))

    #expect(opening.workingParts.isEmpty)
    #expect(partsLines(opening) == ["17:30–24:00 plain, ends the day"])
    expectWhole(opening)
}

@Test func `a stretch wholly inside the working time is one dashed part that does not end the day`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    try desk.stored(desk.globex, monday(9), 60)
    try desk.stored(desk.globex, monday(11), 60)

    let day = try emptyMonday(desk, at: morning)

    #expect(day.openings.map(\.interval).map(partsLine) == ["8:00–9:00", "10:00–11:00", "12:00–24:00"])
    #expect(day.openings.map(\.endsTheDay) == [false, false, true])
    #expect(day.openings.map(partsLines) == [
        ["8:00–9:00 dashed"],
        ["10:00–11:00 dashed"],
        ["12:00–17:00 dashed", "17:00–24:00 plain, ends the day"],
    ])
    day.openings.forEach(expectWhole)
}

@Test func `a working piece under 15 minutes is not dashed and is read with the plain time after it`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    let opening = try onlyOpening(emptyMonday(desk, at: monday(16, 50)))

    #expect(opening.workingParts.isEmpty)
    #expect(partsLines(opening) == ["16:50–24:00 plain, ends the day"])
    expectWhole(opening)
}

@Test func `a working piece under 15 minutes between two dashed parts joins the plain time around it`() throws {
    let desk = try Desk()
    desk.acme.workingHours = clockHours(7, 10)
    desk.globex.workingHours = clockHours(11, 17)
    desk.personal.workingHours = clockHours(11, 17)
    try desk.context.save()
    // Acme is out of office 9:00–9:50, which leaves 9:50–10:00 of its hours, too short to draw.
    let acmeAway = outOfOffice(monday(9), monday(9, 50))
    let day = try PlanningDay(
        desk.day([acmeAway]), workingHours: nineToFive, in: desk.context, now: local(12, 6, 12),
    )

    let opening = try onlyOpening(day)

    #expect(day.workingStretches.map(partsLine) == ["7:00–9:00", "9:50–10:00", "11:00–17:00"])

    #expect(partsLines(opening) == [
        "0:00–7:00 plain", "7:00–9:00 dashed", "9:00–11:00 plain", "11:00–17:00 dashed",
        "17:00–24:00 plain, ends the day",
    ])
    expectWhole(opening)
}

// MARK: - Hours with holes, to midnight, and days off

@Test func `a time in nobody's hours between two dashed parts is a plain part of its own`() throws {
    let desk = try Desk()
    desk.acme.workingHours = clockHours(7, 9)
    desk.globex.workingHours = clockHours(10, 17)
    desk.personal.workingHours = clockHours(10, 17)
    try desk.context.save()

    let opening = try onlyOpening(emptyMonday(desk, at: local(12, 6, 12)))

    #expect(partsLines(opening) == [
        "0:00–7:00 plain", "7:00–9:00 dashed", "9:00–10:00 plain", "10:00–17:00 dashed",
        "17:00–24:00 plain, ends the day",
    ])
    expectWhole(opening)
}

@Test func `hours that end at midnight make the last part dashed, and it ends the day`() throws {
    let desk = try Desk()
    desk.acme.workingHours = clockHours(22, 24)
    try desk.context.save()

    let opening = try onlyOpening(emptyMonday(desk, at: local(12, 6, 12)))

    #expect(partsLines(opening) == [
        "0:00–9:00 plain", "9:00–17:00 dashed", "17:00–22:00 plain", "22:00–24:00 dashed, ends the day",
    ])
    expectWhole(opening)
}

@Test func `a whole day off is one plain part over the whole stretch`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)
    let day = try PlanningDay(
        desk.day([acmeAllDay, globexAllDay]), workingHours: nineToFive, in: desk.context, now: morning,
    )

    let opening = try onlyOpening(day)

    #expect(day.isDayOff)
    #expect(partsLines(opening) == ["8:00–24:00 plain, ends the day"])
    expectWhole(opening)
}

@Test func `with every workspace's hours off the day the later day is one plain part`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.globex)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)

    let day = try emptyMonday(desk, at: local(12, 6, 12))
    let opening = try onlyOpening(day)

    #expect(day.isDayOff)
    #expect(partsLines(opening) == ["0:00–24:00 plain, ends the day"])
    expectWhole(opening)
}

// MARK: - The change of the clocks

@Test(arguments: [(3, 29, 23), (10, 25, 25)])
func `on a day the clocks change the stretch to midnight ends the day after its real length`(
    month: Int, date: Int, hours: Int,
) throws {
    let desk = try Desk()
    let sunday = MeetingDay(local(month, date, 12), in: prague, events: [], choices: CalendarChoices([]))

    let day = try PlanningDay(sunday, workingHours: nineToFive, in: desk.context, now: local(month, date))
    let opening = try onlyOpening(day)

    #expect(opening.interval.duration == TimeInterval(hours * 3600))
    #expect(opening.interval.end == local(month, date + 1))
    #expect(opening.endsTheDay)
    #expect(partsLines(opening) == ["0:00–9:00 plain", "9:00–17:00 dashed", "17:00–24:00 plain, ends the day"])
    expectWhole(opening)
}
