@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #264: a week or a month is read from the store once, and split into
// its days as reading each day alone gives them.

/// What a day's log holds, as plain text, with each entry by its note.
private func lines(_ log: DayLog) -> [String] {
    let items = log.items.map { item in
        "\(item.entry.note) \(Int(item.start.timeIntervalSince(log.day))) \(Int(item.length)) "
            + "\(item.isRunning) \(item.counts)"
    }
    return ["\(log.day.timeIntervalSinceReferenceDate) \(log.total)"] + items
        + log.totals.map { "\($0.workspace.name) \($0.tracked)" }
}

@MainActor
@Test(arguments: HistoryRange.Span.allCases)
func `a range's days, read once, are the days read one by one`(span: HistoryRange.Span) throws {
    let desk = try Desk()
    let now = local(12, 10, 15, 30)
    func add(_ note: String, _ start: Date, _ end: Date?, to workspace: Workspace) throws {
        _ = try insert(desk.context, workspace, start, end, note: note)
    }
    // Before the ranges and into them, over one midnight and over two, up to midnight and from it.
    try add("before", local(11, 3, 9), local(11, 3, 10), to: desk.acme)
    try add("into December", local(11, 30, 22, 15), local(12, 1, 2, 45), to: desk.personal)
    try add("into the week", local(12, 6, 23), local(12, 7, 1), to: desk.acme)
    try add("two nights", local(12, 7, 20), local(12, 9, 4), to: desk.personal)
    try add("up to midnight", local(12, 9, 5), local(12, 10), to: desk.acme)
    try add("from midnight", local(12, 10), local(12, 10, 0, 10), to: desk.personal)
    try add("running", local(12, 10, 15), nil, to: desk.acme)
    let range = HistoryRange(span, containing: now, calendar: prague)

    let totals = try RangeTotals(range, in: desk.context, now: now, calendar: prague)

    let days = totals.bars.flatMap(\.days)
    let alone = try range.bars(calendar: prague).flatMap(\.self).map {
        try DayLog(day: $0, in: desk.context, now: now, calendar: prague)
    }
    #expect(days.map(lines) == alone.map(lines))
    #expect(totals.bars.map(\.days.count) == range.bars(calendar: prague).map(\.count))
    // A day still to come has nothing, not even the running entry.
    #expect(days.last?.items.isEmpty == true)
    #expect(days.contains { $0.items.contains(where: \.isRunning) })
}

@MainActor
@Test func `a range that has not begun reads nothing and has every day, empty`() throws {
    let desk = try Desk()
    _ = try insert(desk.context, desk.acme, local(12, 10, 15), nil)
    let range = HistoryRange(.week, containing: local(12, 21, 9), calendar: prague)

    let totals = try RangeTotals(range, in: desk.context, now: local(12, 10, 15, 30), calendar: prague)

    #expect(totals.isEmpty)
    #expect(totals.bars.flatMap(\.days).count == 7)
}
