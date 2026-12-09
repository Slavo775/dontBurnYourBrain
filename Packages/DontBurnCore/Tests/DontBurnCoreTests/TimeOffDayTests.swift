@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: whose time is off, and when, on the days the card names: a
// part-day entry, one over several days, an all-day one, the days the clocks
// change, and two workspaces of which one is off.

// MARK: - Marks

@Test func `an entry belongs to its calendar's workspace and covers only its own hours`() throws {
    let desk = try Desk()
    let away = outOfOffice(monday(13), monday(15))
    let day = try desk.offDay([away, outOfOffice(monday(9), monday(10), in: globexProjects, key: "ooo-2")])

    #expect(markLines(day, desk) == ["Globex calendar 7 9:00–7 10:00", "Acme calendar 7 13:00–7 15:00"])
    let mark = try #require(day.marks(of: desk.acme.id).first)
    #expect(mark.calendarEventKey == away.key)
    #expect(mark.recordID == nil)
    #expect(!mark.isWorkedAnyway)
    #expect(day.offTimes(of: desk.acme.id) == [stretch(monday(13), monday(15))])
    #expect(day.isOff(desk.acme.id, at: monday(13)))
    #expect(day.isOff(desk.acme.id, at: monday(14, 59)))
    #expect(!day.isOff(desk.acme.id, at: monday(15)))
    #expect(!day.isOff(desk.acme.id, at: monday(12, 59)))
    #expect(!day.isOff(desk.globex.id, at: monday(14)))
    #expect(!day.isOff(desk.personal.id, at: monday(14)))
    #expect(!day.isOff(nil, at: monday(14)))
    #expect(day.offTimes(of: desk.personal.id) == [])
    #expect(try desk.records().isEmpty)
}

@Test func `an entry in a counted calendar with no workspace, an archived one or a deleted one is ignored`() throws {
    let desk = try Desk()
    let away = outOfOffice(monday(0), local(12, 8))
    #expect(try desk.offDay([away], choices: counting((acmeTeam, nil))).marks == [])
    #expect(try desk.offDay([away], choices: counting((acmeTeam, UUID()))).marks == [])

    desk.acme.isArchived = true
    try desk.context.save()

    #expect(try desk.offDay([away]).marks == [])
    #expect(try desk.offDay([away]).counts(calendarEvent("Acme weekly", monday(10), monday(11))))
}

@Test func `a day off by hand with no workspace covers every workspace, one for Acme covers Acme alone`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    let everyone = try desk.offDay()

    #expect(markLines(everyone, desk) == ["all manual 7 0:00–8 0:00"])
    for workspace in [desk.acme.id, desk.globex.id, desk.personal.id, nil] {
        #expect(everyone.isOff(workspace, at: monday(0)))
        #expect(everyone.offTimes(of: workspace) == [everyone.day.bounds])
        #expect(everyone.isOffAllDay(workspace, during: wholeDay))
    }

    let alone = try Desk()
    try alone.timeOff.takeDayOff(monday(12), in: prague, for: alone.acme)
    let acmeOff = try alone.offDay()

    #expect(markLines(acmeOff, alone) == ["Acme manual 7 0:00–8 0:00"])
    #expect(acmeOff.isOff(alone.acme.id, at: monday(12)))
    #expect(!acmeOff.isOff(alone.globex.id, at: monday(12)))
    #expect(!acmeOff.isOff(nil, at: monday(12)))
    #expect(acmeOff.marks(of: nil) == [])
}

// MARK: - The kinds of day

@Test func `a part-day entry makes only its hours off, and the working day is not off all day`() throws {
    let desk = try Desk()
    let day = try desk.offDay([outOfOffice(monday(13), monday(15))])

    #expect(!day.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try !day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
    #expect(try desk.offDay([outOfOffice(monday(9), monday(17))]).isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try desk.offDay([outOfOffice(monday(8), monday(18))]).isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try !desk.offDay([outOfOffice(monday(9), monday(16, 59))]).isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try !desk.offDay([outOfOffice(monday(9), monday(17))]).isOffAllDay(desk.acme.id, during: wholeDay))
}

@Test func `entries that touch or overlap make one stretch, and together can cover the working day`() throws {
    let desk = try Desk()
    let morningOff = outOfOffice(monday(9), monday(12), key: "ooo-1")
    let afternoon = outOfOffice(monday(12), monday(15), key: "ooo-2")
    let evening = outOfOffice(monday(14), monday(17), in: acmeTeam, title: "OOO", key: "ooo-3")
    let day = try desk.offDay([evening, afternoon, morningOff])

    #expect(day.marks.map(\.calendarEventKey) == ["ooo-1", "ooo-2", "ooo-3"])
    #expect(day.offTimes(of: desk.acme.id) == [stretch(monday(9), monday(17))])
    #expect(day.isOffAllDay(desk.acme.id, during: nineToFive))
    let gap = try desk.offDay([morningOff, outOfOffice(monday(13), monday(17), key: "ooo-4")])
    #expect(gap.offTimes(of: desk.acme.id) == [stretch(monday(9), monday(12)), stretch(monday(13), monday(17))])
    #expect(!gap.isOffAllDay(desk.acme.id, during: nineToFive))
}

@Test func `an entry over several days is whole in its mark, and each day is off only inside it`() throws {
    let desk = try Desk()
    let trip = outOfOffice(monday(13), local(12, 9, 11))
    let days = try [monday(12), local(12, 8, 12), local(12, 9, 12)].map { try desk.offDay([trip], on: $0) }

    #expect(days.map { markLines($0, desk) } == Array(repeating: ["Acme calendar 7 13:00–9 11:00"], count: 3))
    #expect(days.map { $0.offTimes(of: desk.acme.id) } == [
        [stretch(monday(13), local(12, 8))],
        [stretch(local(12, 8), local(12, 9))],
        [stretch(local(12, 9), local(12, 9, 11))],
    ])
    #expect(days.map { $0.isOffAllDay(desk.acme.id, during: nineToFive) } == [false, true, false])
    #expect(try desk.offDay([trip], on: local(12, 10, 12)).marks == [])
}

@Test func `an all-day entry covers its days midnight to midnight, though EventKit ends it a second early`() throws {
    let desk = try Desk()
    let oneDay = outOfOffice(monday(0), local(12, 7, 23, 59, second: 59), isAllDay: true)
    let twoDays = outOfOffice(monday(0), local(12, 8, 23, 59, second: 59), key: "ooo-2", isAllDay: true)

    let day = try desk.offDay([oneDay])
    #expect(markLines(day, desk) == ["Acme calendar 7 0:00–8 0:00"])
    #expect(day.offTimes(of: desk.acme.id) == [day.day.bounds])
    #expect(day.isOffAllDay(desk.acme.id, during: wholeDay))
    #expect(try desk.offDay([oneDay], on: local(12, 8, 12)).marks == [])
    let second = try desk.offDay([twoDays], on: local(12, 8, 12))
    #expect(second.offTimes(of: desk.acme.id) == [stretch(local(12, 8), local(12, 9))])
    #expect(try desk.offDay([twoDays], on: local(12, 9, 12)).marks == [])
}

@Test(arguments: [(3, 29, 23.0), (10, 25, 25.0)])
func `on a day the clocks change, an all-day entry and a day off by hand cover all its hours`(
    month: Int, date: Int, hours: Double,
) throws {
    let desk = try Desk()
    let away = outOfOffice(local(month, date), local(month, date, 23, 59, second: 59), isAllDay: true)
    let day = try desk.offDay([away], on: local(month, date, 12))

    #expect(day.offTimes(of: desk.acme.id) == [stretch(local(month, date), local(month, date + 1))])
    #expect(seconds(day.offTimes(of: desk.acme.id)) == hours * 3600)
    #expect(day.isOffAllDay(desk.acme.id, during: wholeDay))

    let taken = try desk.timeOff.takeDayOff(local(month, date, 12), in: prague, for: desk.globex)
    #expect(taken.end.timeIntervalSince(taken.start) == hours * 3600)
    #expect(try desk.offDay(on: local(month, date, 12)).isOffAllDay(desk.globex.id, during: wholeDay))
}

@Test func `an entry over the night the clocks go forward lasts its real time`() throws {
    let desk = try Desk()
    // From 1:30 to 3:30 on the clock is one hour: 2:00 becomes 3:00.
    let day = try desk.offDay([outOfOffice(local(3, 29, 1, 30), local(3, 29, 3, 30))], on: local(3, 29, 12))

    #expect(seconds(day.offTimes(of: desk.acme.id)) == 3600)
    #expect(day.isOff(desk.acme.id, at: local(3, 29, 3)))
}

@Test func `with two workspaces of which one is off, only that one's time and meetings are off`() throws {
    let desk = try Desk()
    let acmeWeekly = calendarEvent("Acme weekly", monday(10), monday(11))
    let globexSync = calendarEvent("Globex sync", monday(10), monday(11), in: globexProjects)
    let away = outOfOffice(monday(0), local(12, 8), isAllDay: true)
    let day = try desk.offDay([acmeWeekly, globexSync, away])

    #expect(day.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(!day.isOffAllDay(desk.globex.id, during: nineToFive))
    #expect(!day.counts(acmeWeekly))
    #expect(day.counts(globexSync))
    #expect(try !day.isWholeDayOff(with: desk.dayPlan(day.day, at: morning), during: nineToFive))
    #expect(day.day.meetings == [acmeWeekly, globexSync])
    #expect(day.day.busy == [stretch(monday(10), monday(11))])
}

@Test func `an OOO entry shown as free makes no mark nor time off, and with others invited is a meeting`() throws {
    let desk = try Desk()
    let note = calendarEvent("OOO", monday(13), monday(15), availability: .free, hasOtherAttendees: false)
    let shared = calendarEvent("OOO: Globex team", monday(10), monday(11), in: globexProjects, availability: .free)
    let day = try desk.offDay([note, shared])

    #expect(day.marks == [])
    #expect(day.day.outOfOffice == [])
    #expect(day.day.meetings == [shared])
    #expect(day.day.busy == [stretch(monday(10), monday(11))])
    #expect(day.counts(shared))
    #expect(!day.isOff(desk.acme.id, at: monday(14)))
    #expect(day.offTimes(of: desk.acme.id) == [])
    #expect(day.offTimes(of: desk.globex.id) == [])
}
