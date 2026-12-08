@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: taking a day off by hand and back, marking time off worked
// anyway, and what a stored record does when its entry moves or goes.

/// Each stored record as `workspace source start–end key`, with `*` when he
/// worked anyway, read as ``markLines(_:_:)`` names them.
private func recordLines(_ desk: Desk) throws -> [String] {
    let names = [desk.acme.id: "Acme", desk.globex.id: "Globex", desk.personal.id: "Personal"]
    return try desk.records().map { record in
        let name = record.workspaceID.map { names[$0] ?? "?" } ?? "all"
        let worked = record.isWorkedAnyway ? " *" : ""
        let key = record.calendarEventKey ?? "-"
        return "\(name) \(record.source) \(onClock(record.start))–\(onClock(record.end)) \(key)\(worked)"
    }
}

/// The one mark of `day`.
private func onlyMark(_ day: TimeOffDay) throws -> TimeOffMark {
    try #require(day.marks.count == 1)
    return try #require(day.marks.first)
}

/// The one mark of `day` that an Out of office entry makes.
private func entryMark(_ day: TimeOffDay) throws -> TimeOffMark {
    try #require(day.marks.count { $0.source == .calendar } == 1)
    return try #require(day.marks.first { $0.source == .calendar })
}

// MARK: - A day off by hand

@Test func `a day off by hand runs from midnight to midnight, for one workspace or for all`() throws {
    let desk = try Desk()

    let acme = try desk.timeOff.takeDayOff(monday(15), in: prague, for: desk.acme)
    let everyone = try desk.timeOff.takeDayOff(local(12, 8, 0, 30), in: prague, for: nil)

    #expect(try recordLines(desk) == ["Acme manual 7 0:00–8 0:00 -", "all manual 8 0:00–9 0:00 -"])
    #expect(acme.workspaceID == desk.acme.id)
    #expect(everyone.workspaceID == nil)
    #expect(try entries(desk.context).isEmpty)
    #expect(try blocks(desk.context).isEmpty)
}

@Test func `taking the same day off twice keeps one record, and a day off for all is apart from one for Acme`() throws {
    let desk = try Desk()
    let first = try desk.timeOff.takeDayOff(monday(0), in: prague, for: desk.acme)

    let again = try desk.timeOff.takeDayOff(local(12, 8) - 1, in: prague, for: desk.acme)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    try desk.timeOff.takeDayOff(monday(13), in: prague, for: nil)

    #expect(again.id == first.id)
    #expect(try recordLines(desk) == ["Acme manual 7 0:00–8 0:00 -", "all manual 7 0:00–8 0:00 -"])
}

@Test func `taking a day off back removes only that workspace's days off by hand on that day`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.globex)
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    try desk.timeOff.takeDayOff(local(12, 8, 12), in: prague, for: desk.acme)
    try desk.timeOff.markWorkedAnyway(entryMark(desk.offDay([outOfOffice(monday(13), monday(15))])))

    try desk.timeOff.takeBackDayOff(monday(20), in: prague, for: desk.acme)

    #expect(try recordLines(desk) == [
        "Globex manual 7 0:00–8 0:00 -", "all manual 7 0:00–8 0:00 -",
        "Acme calendar 7 13:00–7 15:00 ooo-1 *", "Acme manual 8 0:00–9 0:00 -",
    ])

    try desk.timeOff.takeBackDayOff(monday(12), in: prague, for: nil)
    try desk.timeOff.takeBackDayOff(local(12, 10, 12), in: prague, for: desk.globex)

    #expect(try recordLines(desk) == [
        "Globex manual 7 0:00–8 0:00 -", "Acme calendar 7 13:00–7 15:00 ooo-1 *", "Acme manual 8 0:00–9 0:00 -",
    ])
    #expect(try desk.offDay().isOff(desk.globex.id, at: monday(12)))
    #expect(try !desk.offDay().isOff(desk.acme.id, at: monday(12)))
}

// MARK: - Worked anyway

@Test func `worked anyway on a day off by hand sets its mark, the time stays off, and twice changes nothing`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    let mark = try onlyMark(desk.offDay())

    try desk.timeOff.markWorkedAnyway(mark)
    try desk.timeOff.markWorkedAnyway(mark)
    try desk.timeOff.markWorkedAnyway(onlyMark(desk.offDay()))

    #expect(try recordLines(desk) == ["Acme manual 7 0:00–8 0:00 - *"])
    let day = try desk.offDay()
    #expect(markLines(day, desk) == ["Acme manual 7 0:00–8 0:00 *"])
    #expect(day.isOffAllDay(desk.acme.id, during: nineToFive))
    #expect(try entries(desk.context).isEmpty)
}

@Test func `worked anyway on an Out of office entry stores its times, workspace and key, never its title`() throws {
    let desk = try Desk()
    let away = outOfOffice(monday(13), monday(15), title: "OOO: Acme dentist", key: "server-id 1765112400")
    let mark = try onlyMark(desk.offDay([away]))

    try desk.timeOff.markWorkedAnyway(mark)
    try desk.timeOff.markWorkedAnyway(mark)

    #expect(try recordLines(desk) == ["Acme calendar 7 13:00–7 15:00 server-id 1765112400 *"])
    let record = try #require(try desk.records().first)
    let model = try #require(ModelStore.schema.entities.first { $0.name == "TimeOff" })
    #expect(Set(model.attributes.map(\.name)) == [
        "id", "start", "end", "workspaceID", "sourceRaw", "isWorkedAnyway", "calendarEventKey",
    ])
    #expect(model.relationships.isEmpty)
    let reread = try onlyMark(desk.offDay([away]))
    #expect(reread.isWorkedAnyway)
    #expect(reread.recordID == record.id)
    try desk.timeOff.markWorkedAnyway(reread)
    #expect(try desk.records().count == 1)
    #expect(try desk.offDay([away]).isOff(desk.acme.id, at: monday(14)))
}

@Test func `worked anyway is refused once the day off is taken back or its workspace is gone`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: desk.acme)
    let byHand = try onlyMark(desk.offDay())
    let entry = try entryMark(desk.offDay([outOfOffice(monday(13), monday(15), in: globexProjects)]))

    try desk.timeOff.takeBackDayOff(monday(12), in: prague, for: desk.acme)
    desk.context.delete(desk.globex)
    try desk.context.save()

    #expect(throws: TimeOffError.notFound) { try desk.timeOff.markWorkedAnyway(byHand) }
    #expect(throws: TimeOffError.notFound) { try desk.timeOff.markWorkedAnyway(entry) }
    #expect(try desk.records().isEmpty)
}

// MARK: - An entry that moves or goes

@Test func `an entry removed from the calendar takes its mark with it, unless he worked anyway`() throws {
    let desk = try Desk()
    let kept = outOfOffice(monday(13), monday(15), key: "kept")
    let dropped = outOfOffice(monday(9), monday(10), in: globexProjects, key: "dropped")
    #expect(try desk.offDay([kept, dropped]).marks.count == 2)
    try desk.timeOff.markWorkedAnyway(onlyMark(desk.offDay([kept])))

    let removed = try desk.offDay()

    #expect(markLines(removed, desk) == ["Acme calendar 7 13:00–7 15:00 *"])
    #expect(removed.marks.first?.calendarEventKey == "kept")
    #expect(removed.isOff(desk.acme.id, at: monday(14)))
    #expect(!removed.isOff(desk.globex.id, at: monday(9, 30)))
}

@Test func `a stored record of an entry is matched by its key, and the entry's live times win`() throws {
    let desk = try Desk()
    try desk.timeOff.markWorkedAnyway(onlyMark(desk.offDay([outOfOffice(monday(13), monday(15))])))
    let record = try #require(try desk.records().first)

    let moved = try desk.offDay([outOfOffice(monday(14), monday(16))])

    #expect(markLines(moved, desk) == ["Acme calendar 7 14:00–7 16:00 *"])
    #expect(moved.marks.first?.recordID == record.id)
    #expect(moved.offTimes(of: desk.acme.id) == [stretch(monday(14), monday(16))])
    // Another entry's key does not take the record.
    let other = try desk.offDay([outOfOffice(monday(14), monday(16), key: "ooo-2")])
    #expect(markLines(other, desk) == ["Acme calendar 7 13:00–7 15:00 *", "Acme calendar 7 14:00–7 16:00"])
}

@Test func `a stored record of an entry he did not work anyway is no mark once the entry is gone`() throws {
    let desk = try Desk()
    let record = TimeOff(
        workspaceID: desk.acme.id, start: monday(13), end: monday(15), source: .calendar, calendarEventKey: "ooo-1",
    )
    desk.context.insert(record)
    try desk.context.save()

    #expect(try desk.offDay().marks == [])
    let live = try desk.offDay([outOfOffice(monday(13), monday(15))])
    #expect(markLines(live, desk) == ["Acme calendar 7 13:00–7 15:00"])
}

@Test func `records of one entry kept on two Macs merge into one mark`() throws {
    let desk = try Desk()
    let away = outOfOffice(monday(13), monday(15))
    for worked in [false, true] {
        let record = TimeOff(
            workspaceID: desk.acme.id, start: monday(13), end: monday(15), source: .calendar,
            calendarEventKey: away.key,
        )
        record.isWorkedAnyway = worked
        desk.context.insert(record)
    }
    try desk.context.save()

    #expect(try markLines(desk.offDay([away]), desk) == ["Acme calendar 7 13:00–7 15:00 *"])
}
