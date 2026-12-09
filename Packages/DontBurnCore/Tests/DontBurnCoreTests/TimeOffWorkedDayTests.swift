@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130, round 3: "worked anyway" on an Out of office entry keeps only
// the day it was marked on, with the entry's hours on that day. The entry
// runs from Monday 7 December 2026 at 13:00 to Friday 11 December at 11:00,
// in the Acme calendar, unless a test says otherwise.

/// Acme's Out of office from Monday 13:00 to Friday 11:00.
private let week = outOfOffice(monday(13), local(12, 11, 11))

// MARK: - The day he worked

@Test func `worked anyway on one day of an entry over several days flags only that day while it is live`() throws {
    let desk = try Desk()

    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week])))

    #expect(try recordLines(desk) == ["Acme calendar 7 13:00–8 0:00 ooo-1 *"])
    #expect(try markLines(desk.offDay([week]), desk) == ["Acme calendar 7 13:00–11 11:00 *"])
    for date in [local(12, 8, 12), local(12, 9, 12), local(12, 11, 12)] {
        #expect(try markLines(desk.offDay([week], on: date), desk) == ["Acme calendar 7 13:00–11 11:00"])
    }
}

@Test func `once the entry is gone, only the day he worked keeps its mark, on that day's hours`() throws {
    let desk = try Desk()
    let weekly = calendarEvent("Acme weekly", local(12, 9, 10), local(12, 9, 11))
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week])))
    #expect(try !desk.offDay([week, weekly], on: local(12, 9, 12)).counts(weekly))

    let first = try desk.offDay()
    let second = try desk.offDay(on: local(12, 8, 12))
    let third = try desk.offDay([weekly], on: local(12, 9, 12))

    #expect(markLines(first, desk) == ["Acme calendar 7 13:00–8 0:00 *"])
    #expect(first.isOff(desk.acme.id, at: monday(23, 59)))
    #expect(second.marks == [])
    #expect(third.marks == [])
    #expect(!third.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(third.counts(weekly))
}

@Test func `marking a second day adds a record of its own, and each day keeps only its own`() throws {
    let desk = try Desk()
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week])))

    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week], on: local(12, 8, 12))))

    #expect(try recordLines(desk) == ["Acme calendar 7 13:00–8 0:00 ooo-1 *", "Acme calendar 8 0:00–9 0:00 ooo-1 *"])
    #expect(try markLines(desk.offDay([week], on: local(12, 8, 12)), desk) == ["Acme calendar 7 13:00–11 11:00 *"])
    #expect(try markLines(desk.offDay([week], on: local(12, 9, 12)), desk) == ["Acme calendar 7 13:00–11 11:00"])
    #expect(try markLines(desk.offDay(on: local(12, 8, 12)), desk) == ["Acme calendar 8 0:00–9 0:00 *"])
    #expect(try desk.offDay(on: local(12, 9, 12)).marks == [])
}

@Test func `a second mark on the same day stores nothing more, whenever on that day it was read`() throws {
    let desk = try Desk()
    let stale = try entryMark(desk.offDay([week]))

    try desk.timeOff.markWorkedAnyway(stale)
    try desk.timeOff.markWorkedAnyway(stale)
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week], on: monday(23))))
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week], on: local(12, 10, 8))))
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week], on: local(12, 10, 20))))

    #expect(try recordLines(desk) == ["Acme calendar 10 0:00–11 0:00 ooo-1 *", "Acme calendar 7 13:00–8 0:00 ooo-1 *"])
}

@Test func `a part-day entry, or the part of one on its last day, keeps only those hours`() throws {
    let desk = try Desk()
    let friday = local(12, 11, 12)
    let dentist = outOfOffice(local(12, 9, 10), local(12, 9, 12), in: globexProjects, key: "dentist")
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([week], on: friday)))
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([dentist], on: local(12, 9, 12))))

    #expect(try recordLines(desk) == [
        "Acme calendar 11 0:00–11 11:00 ooo-1 *", "Globex calendar 9 10:00–9 12:00 dentist *",
    ])
    let gone = try desk.offDay(on: friday)
    #expect(markLines(gone, desk) == ["Acme calendar 11 0:00–11 11:00 *"])
    #expect(!gone.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(gone.isOff(desk.acme.id, at: local(12, 11, 10, 59)))
    #expect(!gone.isOff(desk.acme.id, at: local(12, 11, 11)))
    #expect(!gone.counts(calendarEvent("Acme stand-up", local(12, 11, 10, 30), local(12, 11, 11))))
    #expect(gone.counts(calendarEvent("Acme review", local(12, 11, 11), local(12, 11, 12))))
}

@Test(arguments: [(3, 29, 23.0), (10, 25, 25.0)])
func `worked anyway on a day the clocks change keeps all that day's hours, and only those`(
    month: Int, date: Int, hours: Double,
) throws {
    let desk = try Desk()
    let trip = outOfOffice(local(month, date - 1, 13), local(month, date + 1, 11))
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([trip], on: local(month, date, 12))))

    let record = try #require(try desk.records().first)
    #expect(try desk.records().count == 1)
    #expect(record.start == local(month, date))
    #expect(record.end == local(month, date + 1))
    #expect(record.end.timeIntervalSince(record.start) == hours * 3600)
    #expect(try desk.offDay([trip], on: local(month, date - 1, 20)).marks.map(\.isWorkedAnyway) == [false])
    #expect(try desk.offDay([trip], on: local(month, date + 1, 9)).marks.map(\.isWorkedAnyway) == [false])

    let gone = try desk.offDay(on: local(month, date, 12))
    #expect(seconds(gone.offTimes(of: desk.acme.id)) == hours * 3600)
    #expect(gone.isOffAllDay(desk.acme.id, during: wholeDay))
    #expect(try desk.offDay(on: local(month, date - 1, 20)).marks == [])
    #expect(try desk.offDay(on: local(month, date + 1, 9)).marks == [])
}

// MARK: - An entry with no key

@Test func `a live entry with no key makes one mark when marked, and a second mark adds no record`() throws {
    let desk = try Desk()
    let keyless = outOfOffice(monday(13), monday(15), key: "")
    let later = outOfOffice(monday(16), monday(17), key: "")
    let stale = try entryMark(desk.offDay([keyless]))

    try desk.timeOff.markWorkedAnyway(stale)
    try desk.timeOff.markWorkedAnyway(stale)
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([keyless])))

    #expect(try desk.records().count == 1)
    #expect(try markLines(desk.offDay([keyless, later]), desk) == [
        "Acme calendar 7 13:00–7 15:00 *", "Acme calendar 7 16:00–7 17:00",
    ])
    #expect(try markLines(desk.offDay(), desk) == ["Acme calendar 7 13:00–7 15:00 *"])
}

@Test func `an entry with no key over several days, marked on one, flags only that day`() throws {
    let desk = try Desk()
    let keyless = outOfOffice(monday(13), local(12, 9, 11), in: globexProjects, key: "")

    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([keyless], on: local(12, 8, 12))))

    #expect(try markLines(desk.offDay([keyless], on: local(12, 8, 12)), desk) == ["Globex calendar 7 13:00–9 11:00 *"])
    #expect(try markLines(desk.offDay([keyless]), desk) == ["Globex calendar 7 13:00–9 11:00"])
    #expect(try markLines(desk.offDay([keyless], on: local(12, 9, 12)), desk) == ["Globex calendar 7 13:00–9 11:00"])
    #expect(try markLines(desk.offDay(on: local(12, 8, 12)), desk) == ["Globex calendar 8 0:00–9 0:00 *"])
}
