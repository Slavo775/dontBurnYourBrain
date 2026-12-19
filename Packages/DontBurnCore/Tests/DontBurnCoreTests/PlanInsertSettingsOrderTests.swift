@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #203: the workspace the form of an insert opens on, the first active
// workspace other than the block's own in the order of Settings, off, off all
// day or outside its hours alike. On the desk's Monday with the sample data's
// hours (Acme 7:00–9:00, Globex 9:00–17:00, Personal the day's 9:00–17:00),
// with no meetings, the Out of office the Dev build's `-DontBurnSampleTimeOff`
// adds, and one planned block from 12:00 to 14:00, at 8:00 unless said.

/// The desk's Monday at `now`, as the form reads it, with the sample data's hours and `timeOff`.
private struct OrderedDay {
    let desk: Desk
    let meetings: MeetingDay

    init(_ timeOff: SampleTimeOff? = nil) throws {
        desk = try Desk()
        try desk.giveSampleHours()
        meetings = desk.day(timeOff.map { SampleData.outOfOffice($0, on: monday(12), in: prague) } ?? [])
    }

    func day(at now: Date = morning) throws -> PlanningDay {
        try PlanningDay(meetings, workingHours: nineToFive, in: desk.context, now: now)
    }

    /// The sample workspace named `name`.
    func workspace(_ name: String) throws -> Workspace {
        try #require([desk.acme, desk.globex, desk.personal].first { $0.name == name })
    }

    /// What the form opens with for `item` at `now`: `Block Acme 12:00+60`
    /// or `Break - 12:00+30`, then its notes, `outside Acme 7:00–9:00`,
    /// `outside day 9:00–17:00` and `off Globex`.
    func form(_ item: NewPlanItem, at now: Date = morning) throws -> String {
        let day = try day(at: now)
        let draft = day.draft(for: item)
        let kind = draft.isBreak ? "Break" : "Block"
        var parts = ["\(kind) \(draft.workspace?.name ?? "-") \(orderClock(draft.start))+\(draft.minutes)"]
        switch day.outsideHours(of: draft) {
        case let .ownHours(name, hours):
            parts.append("outside \(name) \(orderClock(hours.start))–\(orderClock(hours.end))")
        case let .dayHours(hours):
            parts.append("outside day \(orderClock(hours.start))–\(orderClock(hours.end))")
        case nil:
            break
        }
        if let off = day.offWorkspace(of: draft) {
            parts.append("off \(off.name)")
        }
        return parts.joined(separator: ", ")
    }
}

private func orderClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

// MARK: - The order of Settings

/// An insert into the block of the workspace named `block`, with `timeOff`,
/// and the form it opens with, as ``OrderedDay/form(_:at:)`` writes it.
private struct InsertRow: Sendable, CustomTestStringConvertible {
    let timeOff: SampleTimeOff?
    let block: String
    let form: String

    var testDescription: String {
        "\(timeOff?.rawValue ?? "no time off"), I on \(block)"
    }
}

@MainActor
@Test(arguments: [
    InsertRow(timeOff: nil, block: "Globex", form: "Block Acme 12:00+60, outside Acme 7:00–9:00"),
    InsertRow(timeOff: nil, block: "Acme", form: "Block Globex 12:00+45"),
    InsertRow(timeOff: nil, block: "Personal", form: "Block Acme 12:00+60, outside Acme 7:00–9:00"),
    InsertRow(timeOff: .globex, block: "Acme", form: "Block Globex 12:00+45, off Globex"),
    InsertRow(timeOff: .globex, block: "Personal", form: "Block Acme 12:00+60, outside Acme 7:00–9:00"),
    InsertRow(timeOff: .halfDay, block: "Acme", form: "Block Globex 12:00+45, off Globex"),
])
private func `an insert opens on the first other active workspace in Settings, off or outside its hours alike`(
    row: InsertRow,
) throws {
    let ordered = try OrderedDay(row.timeOff)
    let block = try ordered.desk.stored(ordered.workspace(row.block), monday(12), 120)

    let item = try #require(PlanChoice().insert(into: block, now: morning))

    #expect(try ordered.form(item) == row.form)
}

@MainActor
@Test func `an insert follows the order the workspaces were moved to in Settings`() throws {
    let ordered = try OrderedDay()
    // Personal first: Personal, Acme, Globex.
    try WorkspaceRoster(context: ordered.desk.context).move(fromOffsets: [2], toOffset: 0)
    let globex = try ordered.desk.stored(ordered.desk.globex, monday(12), 60)
    let personal = try ordered.desk.stored(ordered.desk.personal, monday(13), 60)

    let intoGlobex = try #require(PlanChoice().insert(into: globex, now: morning))
    let intoPersonal = try #require(PlanChoice().insert(into: personal, now: morning))

    #expect(try ordered.form(intoGlobex) == "Block Personal 12:00+25")
    #expect(try ordered.form(intoPersonal) == "Block Acme 13:00+60, outside Acme 7:00–9:00")
}

@MainActor
@Test func `a due block's insert follows the order of Settings at the next quarter hour`() throws {
    let ordered = try OrderedDay()
    let globex = try ordered.desk.stored(ordered.desk.globex, monday(12), 120)
    let now = monday(12, 20)

    let item = try #require(PlanChoice().insert(into: globex, now: now))

    #expect(try ordered.form(item, at: now) == "Block Acme 12:30+60, outside Acme 7:00–9:00")
}

// MARK: - When no other workspace is left

@MainActor
@Test func `an insert opens on the block's own workspace when no other is active, and as a break with none`() throws {
    let ordered = try OrderedDay()
    let acme = try ordered.desk.stored(ordered.desk.acme, monday(12), 120)
    let roster = WorkspaceRoster(context: ordered.desk.context)
    try roster.archive(ordered.desk.globex)
    try roster.archive(ordered.desk.personal)

    let item = try #require(PlanChoice().insert(into: acme, now: morning))
    #expect(try ordered.form(item) == "Block Acme 12:00+60, outside Acme 7:00–9:00")

    try roster.archive(ordered.desk.acme)
    #expect(try ordered.form(item) == "Break - 12:00+30")
}

@MainActor
@Test func `an insert into a block of an archived workspace opens on the first active one in Settings`() throws {
    let ordered = try OrderedDay()
    let globex = try ordered.desk.stored(ordered.desk.globex, monday(12), 120)
    try WorkspaceRoster(context: ordered.desk.context).archive(ordered.desk.globex)

    let item = try #require(PlanChoice().insert(into: globex, now: morning))

    #expect(try ordered.form(item) == "Block Acme 12:00+60, outside Acme 7:00–9:00")
}

// MARK: - A drag and free time keep today's first choice

@MainActor
@Test func `a drag over a block and a click on free time still open on one whose hours hold the start`() throws {
    let ordered = try OrderedDay()
    try ordered.desk.stored(ordered.desk.globex, monday(12), 120)
    let day = try ordered.day()
    let after = try #require(day.openings.first { $0.interval.start == monday(14) })
    let choice = PlanChoice()

    // Up over Globex's two hours: Acme, first in Settings, is outside its hours at 12:15.
    let drawn = choice.draw(from: monday(14, 40), to: monday(12, 10), in: after)
    #expect(drawn.blockWorkspaceID == nil)
    #expect(day.draft(for: drawn).workspace?.name == "Globex")
    #expect(try ordered.form(choice.click(at: monday(15), in: after)) == "Block Globex 15:00+45")

    // With Globex off all day, the first whose hours hold the start is Personal, never Globex.
    let away = try OrderedDay(.globex)
    try away.desk.stored(away.desk.acme, monday(12), 120)
    let awayDay = try away.day()
    let free = try #require(awayDay.openings.first { $0.interval.start == monday(14) })
    #expect(awayDay.draft(for: choice.draw(from: monday(14, 40), to: monday(12, 10), in: free)).workspace?.name
        == "Personal")
    #expect(try away.form(choice.click(at: monday(15), in: free)) == "Block Personal 15:00+25")
}
