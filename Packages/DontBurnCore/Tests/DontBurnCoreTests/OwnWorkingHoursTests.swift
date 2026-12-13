@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #146: each workspace's own working hours on the day Today plans, read
// in Prague on Monday 7 December 2026 on the sample workspaces of ``Desk``
// (Acme 60 minutes, Globex 45, Personal 25), with the day's hours of Settings,
// General at 9:00 to 17:00 for a workspace without its own. The working day is
// every active workspace's hours, each moment once, and a moment of it is
// working time only while some workspace whose hours hold it is not off.

/// The hours from `start` to `end`, whole hours on the clock.
func clockHours(_ start: Int, _ end: Int) -> WorkingHours {
    WorkingHours(start: start * 60, end: end * 60)
}

extension Desk {
    /// The sample data's hours: Acme 7:00–9:00 and Globex 9:00–17:00 of their own, and Personal none.
    func giveSampleHours() throws {
        acme.workingHours = clockHours(7, 9)
        globex.workingHours = clockHours(9, 17)
        try context.save()
    }
}

/// Each stretch as `start–end`, on Prague's clock, the day's end as `24:00`.
private func ownLines(_ stretches: [DateInterval]) -> [String] {
    stretches.map {
        let end = ownClock($0.end)
        return "\(ownClock($0.start))–\(end == "0:00" ? "24:00" : end)"
    }
}

/// Each opening of `day` as `start–end`, on Prague's clock. Card #153: the openings take the whole day.
private func ownOpenings(_ day: PlanningDay) -> [String] {
    ownLines(day.openings.map(\.interval))
}

/// The working parts of each opening of `day`, where Today draws it dashed.
private func ownParts(_ day: PlanningDay) -> [[String]] {
    day.openings.map { ownLines($0.workingParts) }
}

/// What a new item of `day` in `opening` from `start`, its earliest start unless given, offers, each
/// workspace as `workspace start+minutes`, on Prague's clock.
private func ownOffers(_ day: PlanningDay, _ opening: PlanningDay.Opening, from start: Date? = nil) -> [String] {
    day.offers(from: start ?? opening.earliestStart, until: opening.interval.end)
        .map { "\($0.workspace.name) \(ownClock($0.start))+\($0.minutes)" }
}

/// The stretches of Monday when every workspace of `desk` is off with `events` in its calendars,
/// read from ``TimeOffDay/offTimes(of:)`` as card #133 read them: what nobody's free time holds.
private func everyoneOff(_ desk: Desk, _ events: [CalendarEvent]) throws -> [DateInterval] {
    let day = try desk.offDay(events)
    let free = desk.workspaces.flatMap { DayPlan.stretches(of: day.day.bounds, outside: day.offTimes(of: $0.id)) }
    return DayPlan.stretches(of: day.day.bounds, outside: free)
}

private func ownClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

// MARK: - The working day

@Test func `a workspace with hours and those without make one working day, each moment once`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    let day = try desk.planningDay([], at: monday(6))
    let summary = try day.summary()

    // Acme's 7:00–9:00 touches the 9:00–17:00 of Globex, and of Personal, which works the day's hours.
    #expect(ownLines(day.workingStretches) == ["7:00–17:00"])
    #expect(day.workingDay == stretch(monday(7), monday(17)))
    #expect(ownOpenings(day) == ["6:00–24:00"])
    #expect(ownParts(day) == [["7:00–17:00"]])
    #expect(summary.target == mins(600))
    #expect(summary.unplanned == mins(600))
}

@Test func `a time in nobody's hours is a hole: no opening, no target, and a block there counts nowhere`() throws {
    let desk = try Desk()
    desk.acme.workingHours = clockHours(7, 9)
    desk.globex.workingHours = clockHours(10, 17)
    desk.personal.workingHours = clockHours(10, 17)
    try desk.stored(desk.personal, monday(9), 60)

    let day = try desk.planningDay([], at: monday(6))
    let summary = try day.summary()

    #expect(ownLines(day.workingStretches) == ["7:00–9:00", "10:00–17:00"])
    // Today's timeline still opens at the first start and closes at the last end.
    #expect(day.workingDay == stretch(monday(7), monday(17)))
    // The whole day takes new items, and only the working time is drawn: the hole 9:00–10:00 is not.
    #expect(ownOpenings(day) == ["6:00–9:00", "10:00–24:00"])
    #expect(ownParts(day) == [["7:00–9:00"], ["10:00–17:00"]])
    #expect(day.plan.blocks.count == 1)
    #expect(summary.target == mins(540))
    #expect(summary.planned == 0)
    #expect(summary.workspaces.isEmpty)
    #expect(summary.unplanned == mins(540))
}

@Test(arguments: [(10, 25, 12), (3, 29, 10)])
func `own hours over the change of the clocks last an hour more or less`(month: Int, date: Int, target: Int) throws {
    let desk = try Desk()
    desk.acme.workingHours = clockHours(1, 4)
    try desk.context.save()
    let sunday = MeetingDay(local(month, date, 12), in: prague, events: [], choices: CalendarChoices([]))

    let day = try PlanningDay(sunday, workingHours: nineToFive, in: desk.context, now: local(month, date))

    #expect(ownLines(day.workingStretches) == ["1:00–4:00", "9:00–17:00"])
    // 1:00 to 4:00 lasts four real hours when the clocks go back, and two when they go forward.
    #expect(day.workingStretches.first?.duration == TimeInterval((target - 8) * 3600))
    #expect(try day.summary().target == TimeInterval(target * 3600))
    #expect(ownOpenings(day) == ["0:00–24:00"])
    #expect(ownParts(day) == [["1:00–4:00", "9:00–17:00"]])
}

@Test func `an archived workspace's hours add nothing, and with no active workspace the day's hours count`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let roster = WorkspaceRoster(context: desk.context)

    try roster.archive(desk.acme)
    #expect(try ownLines(desk.planningDay([], at: monday(6)).workingStretches) == ["9:00–17:00"])

    try roster.archive(desk.globex)
    try roster.archive(desk.personal)
    let none = try desk.planningDay([], hours: clockHours(8, 12), at: monday(6))
    #expect(ownLines(none.workingStretches) == ["8:00–12:00"])
    #expect(try none.summary().target == mins(240))
}

// MARK: - What a gap offers

@Test func `a gap offers first the workspaces whose hours hold its start, each at its full default length`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    try desk.stored(desk.personal, monday(7), 90)
    try desk.stored(desk.globex, monday(12), 60)

    let day = try desk.planningDay([], at: monday(6))

    #expect(ownOpenings(day) == ["6:00–7:00", "8:30–12:00", "13:00–24:00"])
    #expect(ownParts(day) == [[], ["8:30–12:00"], ["13:00–17:00"]])
    // 8:30 lies in Acme's hours, and Acme's hour runs on past their end at 9:00.
    #expect(ownOffers(day, day.openings[1]) == ["Acme 8:30+60", "Globex 8:30+45", "Personal 8:30+25"])
    // 13:00 lies in Globex's hours and in the day's hours Personal works.
    #expect(ownOffers(day, day.openings[2]) == ["Globex 13:00+45", "Personal 13:00+25", "Acme 13:00+60"])
}

// MARK: - Working time

@Test func `a workspace off for all its own hours leaves them out, so planned never reads over the target`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    try desk.stored(desk.globex, monday(7), 60)
    try desk.stored(desk.globex, monday(9), 240)
    let acmeOff = outOfOffice(monday(7), monday(9), key: "acme")

    let working = try desk.planningDay([], at: monday(6))
    let day = try desk.planningDay([acmeOff], at: monday(6))
    let summary = try day.summary()

    #expect(ownOpenings(working) == ["6:00–7:00", "8:00–9:00", "13:00–24:00"])
    #expect(ownParts(working) == [[], ["8:00–9:00"], ["13:00–17:00"]])
    #expect(try working.summary().target == mins(600))
    #expect(try working.summary().planned == mins(300))
    // Globex and Personal are never off, so no time is off for everyone.
    #expect(try everyoneOff(desk, [acmeOff]).isEmpty)
    #expect(ownLines(day.workingStretches) == ["9:00–17:00"])
    #expect(day.workingDay == stretch(monday(7), monday(17)))
    // Acme's time off is no obstacle, so the openings stay, and only its working part leaves.
    #expect(ownOpenings(day) == ownOpenings(working))
    #expect(ownParts(day) == [[], [], ["13:00–17:00"]])
    #expect(summary.target == mins(480))
    // Globex's block at 7:00 lies in no working time.
    #expect(summary.planned == mins(240))
    // Its own row counts all of the working day's hours, off or not, as the owner chose.
    #expect(summary.workspaces.map(\.planned) == [mins(300)])
    #expect(!day.isDayOff)

    try desk.stored(desk.globex, monday(13), 240)
    let full = try desk.planningDay([acmeOff], at: monday(6)).summary()

    // "Planned 8:00 of 8:00", though Globex's blocks take 9 hours.
    #expect(full.planned == full.target)
    #expect(full.target == mins(480))
    #expect(full.workspaces.map(\.planned) == [mins(540)])
}

@Test func `a workspace off all day for its own hours is offered in no gap, outside its hours neither`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    try desk.stored(desk.personal, monday(7), 90)
    try desk.stored(desk.globex, monday(12), 60)
    let acmeOff = outOfOffice(monday(7), monday(9), key: "acme")

    let day = try desk.planningDay([acmeOff], at: monday(6))

    #expect(ownOpenings(day) == ["6:00–7:00", "8:30–12:00", "13:00–24:00"])
    #expect(ownParts(day) == [[], ["9:00–12:00"], ["13:00–17:00"]])
    // Acme is not off at 6:00, 8:30 or 13:00, but its time off covers its hours, so it is off all day.
    #expect(day.openings.map { ownOffers(day, $0) } == [
        ["Globex 6:00+45", "Personal 6:00+25"],
        ["Globex 8:30+45", "Personal 8:30+25"],
        ["Globex 13:00+45", "Personal 13:00+25"],
    ])
    #expect(try dayOff(desk, [acmeOff], at: monday(13)).off(desk.acme.id) == .allDay)
}

@Test func `a workspace off for part of its own hours leaves out only that part, and comes first before it`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let acmeLate = outOfOffice(monday(8), monday(9), key: "acme")

    let day = try desk.planningDay([acmeLate], at: monday(6))

    #expect(ownLines(day.workingStretches) == ["7:00–8:00", "9:00–17:00"])
    #expect(ownOpenings(day) == ["6:00–24:00"])
    #expect(ownParts(day) == [["7:00–8:00", "9:00–17:00"]])
    #expect(try day.summary().target == mins(540))
    let whole = try #require(day.openings.first)
    #expect(ownOffers(day, whole, from: monday(7)) == ["Acme 7:00+60", "Globex 7:00+45", "Personal 7:00+25"])
    #expect(ownOffers(day, whole, from: monday(9)) == ["Globex 9:00+45", "Personal 9:00+25", "Acme 9:00+60"])
    #expect(try dayOff(desk, [acmeLate], at: monday(8, 30)).off(desk.acme.id) == .until(monday(9)))
}

// MARK: - When this part is missing

@Test func `with no own hours anywhere, the working time is the day's hours less those everyone is off`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)
    let events = [
        outOfOffice(monday(9), monday(13), key: "acme"),
        outOfOffice(monday(8), monday(14), in: globexProjects, key: "globex"),
    ]

    let day = try desk.planningDay(events)

    let off = try everyoneOff(desk, events)
    #expect(off == [stretch(monday(9), monday(13))])
    #expect(day.workingStretches == DayPlan.stretches(of: mondayWorkingDay, outside: off))
    #expect(ownLines(day.workingStretches) == ["13:00–17:00"])
    #expect(try desk.planningDay().workingStretches == [mondayWorkingDay])
}

@Test func `own hours switched off again leave Today as it was before them`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(15), 45, on: desk.day())
    let before = try desk.planningDay()
    try desk.giveSampleHours()
    let with = try desk.planningDay()

    desk.acme.workingHours = nil
    desk.globex.workingHours = nil
    try desk.context.save()
    let after = try desk.planningDay()

    #expect(try with.summary().target == mins(600))
    #expect(ownOpenings(after) == ownOpenings(before))
    #expect(after.openings.map { ownOffers(after, $0) } == before.openings.map { ownOffers(before, $0) })
    #expect(after.workingDay == before.workingDay)
    let (old, new) = try (before.summary(), after.summary())
    #expect([new.target, new.planned, new.meetings] == [old.target, old.planned, old.meetings])
    #expect(new.unplanned == old.unplanned)
    #expect(new.target == mins(480))
}

// MARK: - The stored hours

@Test func `a stored pair that makes no valid hours reads as none, and setting none clears both`() {
    let acme = Workspace(name: "Acme", color: .teal)
    // One side alone, an end at or before the start, under 15 minutes, past midnight, before midnight.
    let pairs: [(Int?, Int?)] = [(420, nil), (nil, 540), (540, 540), (600, 540), (540, 550), (1380, 1500), (-60, 540)]
    for (start, end) in pairs {
        acme.workingHoursStart = start
        acme.workingHoursEnd = end
        #expect(acme.workingHours == nil, "\(start.map(String.init) ?? "nil")–\(end.map(String.init) ?? "nil")")
    }
    acme.workingHoursStart = 0
    acme.workingHoursEnd = 24 * 60
    #expect(acme.workingHours == clockHours(0, 24))

    acme.workingHours = nil

    #expect(acme.workingHoursStart == nil)
    #expect(acme.workingHoursEnd == nil)
}

@Test func `hours two Macs changed side by side that merge into no valid hours give the day's hours`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    // One Mac moved Acme to 10:00–12:00 and the other to 5:00–6:00, and the merge kept one's start and
    // the other's end.
    desk.acme.workingHoursStart = 10 * 60
    desk.acme.workingHoursEnd = 6 * 60
    try desk.context.save()

    let day = try desk.planningDay([], at: monday(6))

    #expect(desk.acme.workingHours == nil)
    #expect(ownLines(day.workingStretches) == ["9:00–17:00"])
    #expect(try day.summary().target == mins(480))
    let whole = try #require(day.openings.first)
    #expect(ownOffers(day, whole, from: monday(9)) == ["Acme 9:00+60", "Globex 9:00+45", "Personal 9:00+25"])
}
