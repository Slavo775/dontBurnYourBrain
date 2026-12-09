@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #133: the day Today plans on its timeline, read in Prague on Monday 7
// December 2026 on the sample workspaces of ``Desk`` (Acme 60 minutes, Globex
// 45, Personal 25), with the Acme calendar in Acme and the Globex calendar in
// Globex: its openings over the whole day, their parts in the working day,
// what each offers, the hours when every workspace is off, a whole day off,
// and its summary.

/// Acme weekly from 10 to 11 and Globex sync from 14 to 14:30.
private let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
private let sync = calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects)

extension Desk {
    /// The planning day of Monday with `events` in the desk's calendars, at `now`.
    func planningDay(
        _ events: [CalendarEvent] = [weekly, sync], hours: WorkingHours = nineToFive, at now: Date = morning,
    ) throws -> PlanningDay {
        try PlanningDay(day(events), workingHours: hours, in: context, now: now)
    }
}

/// Each opening as `start–end`, on Prague's clock, the day's end as `24:00`.
private func openingLines(_ day: PlanningDay) -> [String] {
    day.openings.map { stretchLine($0.interval) }
}

/// The working parts of `opening`, where Today draws it, each as `start–end`.
private func partLines(_ opening: PlanningDay.Opening) -> [String] {
    opening.workingParts.map(stretchLine)
}

/// What a new item in `opening` from `start`, its earliest start unless
/// given, offers: each workspace as `workspace start+minutes`, on Prague's clock.
private func offerLines(_ day: PlanningDay, _ opening: PlanningDay.Opening, from start: Date? = nil) -> [String] {
    day.offers(from: start ?? opening.earliestStart, until: opening.interval.end)
        .map { "\($0.workspace.name) \(clock($0.start))+\($0.minutes)" }
}

private func stretchLine(_ interval: DateInterval) -> String {
    let end = clock(interval.end)
    return "\(clock(interval.start))–\(end == "0:00" ? "24:00" : end)"
}

private func clock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

// MARK: - Openings and offers

@Test func `each free gap from now to midnight is an opening that offers every workspace its default length`() throws {
    let desk = try Desk()

    let day = try desk.planningDay()

    #expect(openingLines(day) == ["8:00–10:00", "11:00–14:00", "14:30–24:00"])
    // Only the parts in the working day are drawn.
    #expect(day.openings.map(partLines) == [["9:00–10:00"], ["11:00–14:00"], ["14:30–17:00"]])
    #expect(day.openings.map { offerLines(day, $0) } == [
        ["Acme 8:00+60", "Globex 8:00+45", "Personal 8:00+25"],
        ["Acme 11:00+60", "Globex 11:00+45", "Personal 11:00+25"],
        ["Acme 14:30+60", "Globex 14:30+45", "Personal 14:30+25"],
    ])
}

@Test func `a gap or a working part shorter than 15 minutes is left out, and an offer is cut to the gap`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 50, on: desk.day([weekly, sync]))
    try desk.add(desk.globex, monday(11), 165, on: desk.day([weekly, sync]))
    try desk.add(desk.personal, monday(14, 30), 140, on: desk.day([weekly, sync]))

    let day = try desk.planningDay()

    // 9:50–10:00 lasts 10 minutes. The working part 16:50–17:00 too.
    #expect(openingLines(day) == ["8:00–9:00", "13:45–14:00", "16:50–24:00"])
    #expect(day.openings.map(partLines) == [[], ["13:45–14:00"], []])
    #expect(offerLines(day, day.openings[1]) == ["Acme 13:45+15", "Globex 13:45+15", "Personal 13:45+15"])
}

@Test func `an opening offers its next quarter hour, or its next minute when that leaves too little`() throws {
    let desk = try Desk()

    let day = try desk.planningDay(at: monday(9, 5))

    #expect(openingLines(day) == ["9:05–10:00", "11:00–14:00", "14:30–24:00"])
    #expect(day.openings[0].earliestStart == monday(9, 15))
    #expect(offerLines(day, day.openings[0]) == ["Acme 9:15+45", "Globex 9:15+45", "Personal 9:15+25"])
    #expect(PlanningDay.start(in: stretch(monday(9, 5), monday(9, 25))) == monday(9, 5))
    #expect(PlanningDay.start(in: stretch(monday(9, 5).addingTimeInterval(30), monday(9, 25))) == monday(9, 6))
    #expect(PlanningDay.start(in: stretch(monday(9, 5).addingTimeInterval(30), monday(9, 30))) == monday(9, 15))
    #expect(PlanningDay.start(in: stretch(monday(9), monday(9, 15))) == monday(9))
}

@Test func `with no calendar the rest of the day is one opening, and a block added by a click splits it`() throws {
    let desk = try Desk()
    let noCalendar = MeetingDay(monday(12), in: prague, events: [], choices: CalendarChoices([]))
    let day = try PlanningDay(noCalendar, workingHours: nineToFive, in: desk.context, now: morning)
    let opening = try #require(day.openings.first)
    let draft = day.draft(for: NewPlanItem(start: monday(9), minutes: nil, end: opening.interval.end))

    try desk.planner.add(draft, on: noCalendar, now: morning)
    let after = try PlanningDay(noCalendar, workingHours: nineToFive, in: desk.context, now: morning)

    #expect(openingLines(day) == ["8:00–24:00"])
    #expect(day.openings.map(partLines) == [["9:00–17:00"]])
    #expect(try day.summary().target == mins(480))
    #expect(try day.summary().meetings == 0)
    #expect(openingLines(after) == ["8:00–9:00", "10:00–24:00"])
    #expect(try after.summary().planned == mins(60))
}

@Test func `the working hours say where an opening is drawn, and a block outside them counts only inside`() throws {
    let desk = try Desk()
    try desk.add(desk.personal, monday(16), 60, on: desk.day([weekly, sync]))
    let early = WorkingHours(start: 8 * 60, end: 16 * 60 + 30)

    let day = try desk.planningDay(hours: early, at: monday(7))
    let summary = try day.summary()

    #expect(openingLines(day) == ["7:00–10:00", "11:00–14:00", "14:30–16:00", "17:00–24:00"])
    #expect(day.openings.map(partLines) == [["8:00–10:00"], ["11:00–14:00"], ["14:30–16:00"], []])
    #expect(day.plan.blocks.count == 1)
    #expect(summary.target == mins(510))
    #expect(summary.workspaces.map(\.planned) == [mins(30)])
    // 16:30–17:00.
    #expect(summary.outsideHours == mins(30))
}

// MARK: - Workspaces that are off

@Test func `a workspace that is off is not offered where an opening starts in its time off`() throws {
    let desk = try Desk()
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects)

    let day = try desk.planningDay([weekly, sync, globexMorning], at: monday(9))

    #expect(openingLines(day) == ["9:00–10:00", "11:00–14:00", "14:30–24:00"])
    #expect(day.openings.map { offerLines(day, $0) } == [
        ["Acme 9:00+60", "Personal 9:00+25"],
        ["Acme 11:00+60", "Personal 11:00+25"],
        ["Acme 14:30+60", "Globex 14:30+45", "Personal 14:30+25"],
    ])
    // Acme and Personal work all morning, so no time is left out.
    #expect(day.workingStretches == [mondayWorkingDay])
    #expect(try day.summary().target == mins(480))
}

@Test func `an offer ends where its workspace's next time off begins`() throws {
    let desk = try Desk()
    let acmeAfternoon = outOfOffice(monday(15), monday(16))

    let day = try desk.planningDay([weekly, sync, acmeAfternoon])

    #expect(offerLines(day, day.openings[2]) == ["Acme 14:30+30", "Globex 14:30+45", "Personal 14:30+25"])
}

@Test func `the hours when every workspace is off are not drawn but free, and the target leaves them out`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)
    let acmeMorning = outOfOffice(monday(9), monday(13), key: "acme")
    let globexLonger = outOfOffice(monday(8), monday(14), in: globexProjects, key: "globex")

    let day = try desk.planningDay([weekly, sync, acmeMorning, globexLonger])

    #expect(day.everyoneOff == [stretch(monday(9), monday(13))])
    // Acme weekly does not count while Acme is off, so the morning is one opening.
    #expect(openingLines(day) == ["8:00–14:00", "14:30–24:00"])
    #expect(day.openings.map(partLines) == [["13:00–14:00"], ["14:30–17:00"]])
    #expect(offerLines(day, day.openings[0], from: monday(13)) == ["Acme 13:00+60"])
    #expect(offerLines(day, day.openings[1]) == ["Acme 14:30+60", "Globex 14:30+45"])
    // 9:00–13:00, when every workspace is off, is no working time.
    #expect(day.workingStretches == [stretch(monday(13), monday(17))])
    #expect(openingLines(day) == ["13:00–14:00", "14:30–17:00"])
    #expect(day.openings.map(offerLines) == [["Acme 13:00+60"], ["Acme 14:30+60", "Globex 14:30+45"]])
    #expect(!day.isDayOff)
    #expect(try day.summary().target == mins(240))
    // 13:00–14:00 and 14:30–17:00: the hours when everyone is off are not left without a plan.
    #expect(try day.summary().unplanned == mins(60 + 150))
}

@Test func `when every workspace is off all day the day is off, with no free time drawn and no target`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)

    let day = try desk.planningDay([weekly, sync, acmeAllDay, globexAllDay])

    #expect(day.isDayOff)
    // No meeting counts, so the rest of the day is one opening, drawn nowhere.
    #expect(openingLines(day) == ["8:00–24:00"])
    #expect(day.openings.map(partLines) == [[]])
    #expect(try day.summary().target == 0)
    #expect(try day.summary().unplanned == 0)
}

@Test func `a day off follows the working hours: time off over the whole working day makes the day off`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)
    let events = [
        weekly, sync, outOfOffice(monday(9), monday(13), key: "acme"),
        outOfOffice(monday(9), monday(13), in: globexProjects, key: "globex"),
    ]
    let mornings = WorkingHours(start: 9 * 60, end: 13 * 60)

    #expect(try !desk.planningDay(events).isDayOff)
    #expect(try desk.planningDay(events, hours: mornings).isDayOff)
    #expect(try desk.planningDay(events, hours: mornings).openings.allSatisfy(\.workingParts.isEmpty))
}

// MARK: - The summary

@Test func `the summary of the planning day is the plan's within the working day`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60, on: desk.day([weekly, sync]))
    try desk.add(desk.globex, monday(15), 45, on: desk.day([weekly, sync]))

    let summary = try desk.planningDay().summary()

    #expect(summary.target == mins(480))
    // 10:00–11:00, 11:00–12:00, 14:00–14:30 and 15:00–15:45.
    #expect(summary.planned == mins(60 + 60 + 30 + 45))
    #expect(summary.meetings == mins(90))
    #expect(summary.workspaces.map(\.planned) == [mins(60), mins(45)])
    // 9:00–10:00, 12:00–14:00, 14:30–15:00 and 15:45–17:00.
    #expect(summary.unplanned == mins(60 + 120 + 30 + 75))
}

/// The Dev build's sample day: the sample data seeded at 9:05 on Tuesday 8
/// December, Acme running with 1:24 left, and both sample calendars counted.
/// Acme works 7:00–9:00, Globex 9:00–17:00, and Personal the day's 9:00–17:00.
@Test func `the sample day at 9:05 with Acme running matches a count by hand`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let now = tuesday(9, 5)
    try SampleData.seed(into: context, now: now, calendar: prague)
    try TimerScenario.running.apply(to: context, now: now)
    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let meetings = MeetingDay(now, in: prague, events: SampleData.meetings(on: now, in: prague), choices: counted)

    let day = try PlanningDay(meetings, workingHours: nineToFive, in: context, now: now)
    let summary = try day.summary()

    #expect(summary.target == mins(480))
    // The running 9:00–10:29, the meetings to 11:30, the lunch break 12:00–13:00,
    // Globex 14:00–15:00 and Personal 16:00–16:45.
    #expect(summary.planned == mins(150 + 60 + 60 + 45))
    // Acme weekly 9:30–10:00, Globex planning 10:00–11:00 and Acme design review 10:30–11:30.
    #expect(summary.meetings == mins(120))
    #expect(summary.workspaces.map(\.workspace.name) == ["Acme", "Globex", "Personal"])
    // Acme: its running block from 9:00 to 10:29.
    #expect(summary.workspaces.map(\.planned) == [mins(89), mins(60), mins(45)])
    #expect(summary.workspaces.map(\.done) == [mins(5), 0, 0])
    #expect(summary.breaks == mins(60))
    // 11:30–12:00, 13:00–14:00, 15:00–16:00 and 16:45–17:00.
    #expect(summary.unplanned == mins(30 + 60 + 60 + 15))
    #expect(openingLines(day) == ["11:30–12:00", "13:00–14:00", "15:00–16:00", "16:45–24:00"])
    // The hours touch at 9:00, so the working day is one stretch, 7:00–17:00.
    #expect(summary.target == mins(600))
    // Acme's work 7:05–7:35, the running block 8:29–9:00, then it and the meetings to 11:30,
    // Globex 11:30–12:30 and Personal 14:00–14:45. Acme's break 7:00–7:05 and Globex's
    // meeting entry 7:35–8:05 are no work, and the work before 7:00 is outside the day.
    #expect(summary.planned == mins(30 + 31 + 150 + 60 + 45))
    // Acme weekly 9:30–10:00, Globex planning 10:00–11:00 and Acme design review 10:30–11:30.
    #expect(summary.meetings == mins(120))
    #expect(summary.workspaces.map(\.workspace.name) == ["Acme", "Globex", "Personal"])
    // Acme: its running block from 8:29 to 10:29, whole. Its done block plans nothing.
    #expect(summary.workspaces.map(\.planned) == [mins(120), mins(60), mins(45)])
    // Acme: its work 7:05–7:35 and the running block 8:29–9:05.
    #expect(summary.workspaces.map(\.done) == [mins(30 + 36), 0, 0])
    // 12:30–14:00 and 14:45–17:00.
    #expect(summary.unplanned == mins(90 + 135))
    #expect(openingLines(day) == ["12:30–14:00", "14:45–17:00"])
}
