@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: when the whole day is off, which meetings are not counted, and
// that with no calendar and no day off by hand nothing is ever off.

/// An Out of office entry of `calendarID` over the whole of Monday.
private func allMonday(in calendarID: String = acmeTeam) -> CalendarEvent {
    outOfOffice(monday(0), local(12, 8), in: calendarID, key: "all-monday-\(calendarID)", isAllDay: true)
}

// MARK: - The whole day

@Test func `a day off by hand for every workspace makes the whole day off, whatever is planned`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10), 60)
    try desk.stored(desk.globex, monday(14), 45)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    let day = try desk.offDay()

    #expect(try day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
}

@Test func `the whole day is off only once every workspace with a counted calendar is off all day`() throws {
    let desk = try Desk()
    let acmeOnly = try desk.offDay([allMonday()])
    let both = try desk.offDay([allMonday(), allMonday(in: globexProjects)])

    #expect(try !acmeOnly.isWholeDayOff(with: desk.dayPlan(acmeOnly.day, at: morning), during: nineToFive))
    #expect(try both.isWholeDayOff(with: desk.dayPlan(both.day, at: morning), during: nineToFive))

    // Globex off by hand instead of by its calendar counts the same.
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.globex)
    let mixed = try desk.offDay([allMonday()])
    #expect(try mixed.isWholeDayOff(with: desk.dayPlan(mixed.day, at: morning), during: nineToFive))
}

@Test func `the whole day is off only once every workspace with a planned block is off all day`() throws {
    let desk = try Desk()
    let acmeCalendar = counting((acmeTeam, desk.acme.id))
    let day = try desk.offDay([allMonday()], choices: acmeCalendar)
    #expect(try day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))

    try desk.stored(desk.globex, monday(14), 45)

    #expect(try !day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.globex)
    let globexOff = try desk.offDay([allMonday()], choices: acmeCalendar)
    #expect(try globexOff.isWholeDayOff(with: desk.dayPlan(globexOff.day, at: morning), during: nineToFive))
}

@Test func `with no calendar and nothing planned, one workspace off all day makes the whole day off`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.personal)
    let day = try desk.offDay(choices: CalendarChoices([]))

    #expect(try day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
}

@Test func `time off for part of the working day never makes the whole day off`() throws {
    let desk = try Desk()
    let day = try desk.offDay([
        outOfOffice(monday(9), monday(16), key: "acme"),
        outOfOffice(monday(9), monday(17), in: globexProjects, key: "globex"),
    ])

    #expect(day.isOffAllDay(desk.globex.id, during: nineToFive))
    #expect(!day.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try !day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
}

@Test(arguments: [WorkingHours(start: 10 * 60, end: 10 * 60), WorkingHours(start: 17 * 60, end: 9 * 60)])
func `an empty working day is never off all day nor the whole day off, while 9 to 17 still is`(
    hours: WorkingHours,
) throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    let everyone = try desk.offDay()
    let plan = try desk.dayPlan(everyone.day, at: morning)

    #expect(hours.interval(on: everyone.day, in: prague).duration == 0)
    for workspace in [desk.acme.id, desk.globex.id, desk.personal.id, nil] {
        #expect(!everyone.isOffAllDay(workspace, during: hours))
        #expect(everyone.isOffAllDay(workspace, during: nineToFive))
        #expect(everyone.offTimes(of: workspace) == [everyone.day.bounds])
    }
    #expect(!everyone.isWholeDayOff(with: plan, during: hours))
    #expect(everyone.isWholeDayOff(with: plan, during: nineToFive))

    // An hour off in the one workspace with a calendar stays an hour.
    let other = try Desk()
    let hour = try other.offDay([outOfOffice(monday(10), monday(11))], choices: counting((acmeTeam, other.acme.id)))
    #expect(!hour.isOffAllDay(other.acme.id, during: hours))
    #expect(try !hour.isWholeDayOff(with: other.dayPlan(hour.day, at: morning), during: hours))
    #expect(hour.isOff(other.acme.id, at: monday(10, 30)))
}

// MARK: - With no calendar and no day off by hand

@Test(arguments: [monday(12), local(3, 29, 12), local(10, 25, 12)])
func `with no calendar and no day off by hand, nothing is ever off and every meeting counts`(date: Date) throws {
    let desk = try Desk()
    let sample = SampleData.meetings(on: date, in: prague)
    try desk.stored(desk.acme, prague.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date, 60)
    let days = try [
        desk.offDay(on: date, choices: CalendarChoices([])),
        desk.offDay(sample, on: date, choices: CalendarChoices([])),
        desk.offDay(sample, on: date),
        TimeOffDay(desk.day(sample, on: date, choices: bothCounted), in: desk.context),
    ]

    for day in days {
        let plan = try desk.dayPlan(day.day, at: day.day.bounds.start)
        #expect(day.marks == [])
        #expect(day.day.outOfOffice == [])
        #expect(!day.isWholeDayOff(with: plan, during: nineToFive))
        #expect(!day.isWholeDayOff(with: plan, during: wholeDay))
        for workspace in [desk.acme.id, desk.globex.id, desk.personal.id, nil] {
            #expect(day.offTimes(of: workspace) == [])
            #expect(!day.isOffAllDay(workspace, during: nineToFive))
            #expect(!day.isOff(workspace, at: date))
        }
        #expect(sample.allSatisfy(day.counts))
    }
    #expect(try desk.records().isEmpty)
}

// MARK: - Not counted

@Test func `a meeting of a workspace that is off is not counted, and touching is not overlapping`() throws {
    let desk = try Desk()
    let day = try desk.offDay([outOfOffice(monday(13), monday(15))])
    let counted = [
        calendarEvent("Acme before", monday(12), monday(13)),
        calendarEvent("Acme after", monday(15), monday(16)),
        calendarEvent("Globex sync", monday(13), monday(15), in: globexProjects),
    ]
    let notCounted = [
        calendarEvent("Acme into it", monday(12, 30), monday(13, 30)),
        calendarEvent("Acme inside", monday(14), monday(14, 30)),
        calendarEvent("Acme out of it", monday(14, 30), monday(16)),
        calendarEvent("Acme around it", monday(12), monday(16)),
    ]

    #expect(counted.allSatisfy(day.counts))
    #expect(!notCounted.contains(where: day.counts))
}

@Test func `a meeting with no workspace is not counted only while a day off for every workspace covers it`() throws {
    let desk = try Desk()
    let choices = counting((acmeTeam, desk.acme.id), (globexProjects, nil))
    let noWorkspace = calendarEvent("Globex sync", monday(10), monday(11), in: globexProjects)
    let acmeWeekly = calendarEvent("Acme weekly", monday(10), monday(11))

    let acmeOff = try desk.offDay([allMonday()], choices: choices)
    #expect(acmeOff.counts(noWorkspace))
    #expect(!acmeOff.counts(acmeWeekly))

    // Each workspace off on its own is not a day off for every workspace.
    for workspace in [desk.globex, desk.personal] {
        try desk.timeOff.takeDayOff(monday(12), in: prague, for: workspace)
    }
    #expect(try desk.offDay([allMonday()], choices: choices).counts(noWorkspace))

    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    let everyone = try desk.offDay([allMonday()], choices: choices)
    #expect(!everyone.counts(noWorkspace))
    #expect(!everyone.counts(acmeWeekly))
    #expect(everyone.counts(calendarEvent("Tuesday sync", local(12, 8, 10), local(12, 8, 11), in: globexProjects)))
}
