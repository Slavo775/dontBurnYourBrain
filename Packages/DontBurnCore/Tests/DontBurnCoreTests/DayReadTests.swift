@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #191: what Today shows of a day it can read only in part, see
// ``DayRead``. Entries that cannot be read give nothing, a plan or a
// timeline that cannot be read gives the day's entries alone under a line
// that says which. Today, tomorrow and yesterday of the Dev build's sample
// set at ``listMoment``, or the desk's Monday, as in ``DayListTests``.

/// A read of a day: its entries, its plan or its timeline.
enum DayReadPart: Equatable {
    case entries, plan, timeline
}

/// A day read as Today reads it, with one read that cannot be read.
struct DayReading {
    /// `whole`, `entries only` or `unreadable`.
    let outcome: String
    /// The list Today shows: the whole day's or its entries alone, or `nil` when unreadable.
    let list: DayList?
    /// The entries the outcome holds for the totals, or `nil` when unreadable.
    let log: DayLog?
    /// The reads that ran, in order.
    let ran: [DayReadPart]
    /// The day's entries, as read with no read failing.
    let entries: DayLog
    /// The day's timeline, as read with no read failing.
    let timeline: DayTimeline

    /// Reads the day of `log`, `timeline` and `plan` through ``DayRead``,
    /// the `failing` read giving `nil`, and its `whole` list as Today lists it.
    init<Plan>(
        failing: DayReadPart?, log: DayLog, timeline: DayTimeline, plan: Plan,
        whole: (DayTimeline, Plan) -> DayList,
    ) {
        var ran: [DayReadPart] = []
        let read = DayRead(calendar: prague) {
            ran.append(.entries)
            return failing == .entries ? nil : log
        } plan: { _ in
            ran.append(.plan)
            return failing == .plan ? nil : plan
        } timeline: { _ in
            ran.append(.timeline)
            return failing == .timeline ? nil : timeline
        }
        switch read {
        case let .whole(log, timeline, plan):
            (outcome, list, self.log) = ("whole", whole(timeline, plan), log)
        case let .entriesOnly(log, list):
            (outcome, self.list, self.log) = ("entries only", list, log)
        case .unreadable:
            (outcome, list, self.log) = ("unreadable", nil, nil)
        }
        self.ran = ran
        entries = log
        self.timeline = timeline
    }
}

extension SampleDay {
    /// The day `days` from today as Today reads it, with `failing` the read
    /// that cannot be read: a past day with its ``PastPlan``, today and a
    /// later day with their ``PlanningDay``.
    func read(_ days: Int, failing: DayReadPart?) throws -> DayReading {
        let day = try #require(prague.date(byAdding: .day, value: days, to: now))
        let meetings = meetings(on: day)
        let log = try DayLog(day: day, in: context, now: now, calendar: prague)
        let timeline = try DayTimeline(
            day: day, entries: log.items, meetings: meetings, choices: meetings.choices, in: context, now: now,
            calendar: prague,
        )
        if days < 0 {
            let past = try PastPlan(meetings, log: log, workingHours: .standard, in: context, now: now)
            return DayReading(failing: failing, log: log, timeline: timeline, plan: past) { DayList($0, past: $1) }
        }
        let planning = try PlanningDay(meetings, workingHours: .standard, in: context, now: now)
        return DayReading(failing: failing, log: log, timeline: timeline, plan: planning) {
            DayList($0, planning: $1)
        }
    }
}

/// The desk's Monday as Today reads it on Tuesday at 9:00, a past day, with
/// `failing` the read that cannot be read.
private func pastRead(_ desk: Desk, failing: DayReadPart?) throws -> DayReading {
    let day = try DeskDay(desk, at: tuesday(9))
    let past = try PastPlan(day.meetings, log: day.log, workingHours: nineToFive, in: desk.context, now: tuesday(9))
    return DayReading(failing: failing, log: day.log, timeline: day.timeline, plan: past) { DayList($0, past: $1) }
}

/// The desk's Monday as Today reads it at noon, with `events` in its
/// calendars and `failing` the read that cannot be read.
private func todayRead(_ desk: Desk, _ events: [CalendarEvent] = [], failing: DayReadPart?) throws -> DayReading {
    let day = try DeskDay(desk, events)
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: monday(12))
    return DayReading(failing: failing, log: day.log, timeline: day.timeline, plan: planning) {
        DayList($0, planning: $1)
    }
}

/// The row ids of the entries `log` holds, as their rows have them on the timeline.
private func entryIDs(of log: DayLog) -> [String] {
    log.items.map { "entry \($0.entry.id)" }
}

/// The ids of the entry items of `timeline`.
private func entryIDs(of timeline: DayTimeline) -> [String] {
    timeline.items.compactMap { item in
        guard case .entry = item.kind else { return nil }
        return item.id
    }
}

/// What every intent does on each row of `list` that `ids` name: Return,
/// VoiceOver's "Add break…", Delete and ⇧Delete, as ``actionLine(_:)`` writes it.
private func actions(_ list: DayList, on ids: [String]) -> [[String]] {
    let intents: [DayList.Intent] = [.open, .addBreak, .remove, .removeSeries]
    return ids.map { id in intents.map { actionLine(list.action($0, on: id)) } }
}

/// The line a day of entries alone has when `failing` could not be read.
private func unread(_ failing: DayReadPart) -> DayList.Unread? {
    failing == .plan ? .plan : .timeline
}

// MARK: - Which outcome each failure gives

@Test(arguments: [0, 1, -1])
func `entries that cannot be read give nothing, and neither the plan nor the timeline is read`(days: Int) throws {
    let read = try SampleDay().read(days, failing: .entries)

    #expect(read.outcome == "unreadable")
    #expect(read.list == nil)
    #expect(read.ran == [.entries])
}

@Test(arguments: [0, 1, -1])
func `a plan that cannot be read lists the entries alone under its line, and the timeline is not read`(
    days: Int,
) throws {
    let read = try SampleDay().read(days, failing: .plan)
    let (log, timeline) = (read.entries, read.timeline)
    let list = try #require(read.list)

    #expect(read.outcome == "entries only")
    #expect(read.ran == [.entries, .plan])
    #expect(list.unread == .plan)
    #expect(!list.canPlan)
    #expect(list.bounds == timeline.bounds)
    #expect(list.rows.map(\.id) == entryIDs(of: log))
    // The totals above the rows are those of the entries read.
    #expect(read.log?.items.map(\.id) == log.items.map(\.id))
    #expect(read.log?.total == log.total)
}

@Test(arguments: [0, 1, -1])
func `a timeline that cannot be read lists the entries alone under its own line`(days: Int) throws {
    let read = try SampleDay().read(days, failing: .timeline)
    let (log, timeline) = (read.entries, read.timeline)
    let list = try #require(read.list)

    #expect(read.outcome == "entries only")
    #expect(read.ran == [.entries, .plan, .timeline])
    #expect(list.unread == .timeline)
    #expect(!list.canPlan)
    #expect(list.bounds == timeline.bounds)
    #expect(list.rows.map(\.id) == entryIDs(of: log))
    #expect(read.log?.items.map(\.id) == log.items.map(\.id))
}

@Test(arguments: [0, 1, -1])
func `a day read whole is listed as before, with no line`(days: Int) throws {
    let day = try SampleDay()
    let read = try day.read(days, failing: nil)
    let list = try #require(read.list)
    let before = try day.shown(days).list

    #expect(read.outcome == "whole")
    #expect(read.ran == [.entries, .plan, .timeline])
    #expect(list.unread == nil)
    #expect(before.unread == nil)
    #expect(rowLines(of: list) == rowLines(of: before))
    #expect(list.canPlan == (days >= 0))
    #expect(list.empty == before.empty)
}

// MARK: - The rows of a day of entries alone

@Test(arguments: [DayReadPart.plan, .timeline])
func `today's entries alone are its entries, the running block's too, and no other row`(
    failing: DayReadPart,
) throws {
    let day = try SampleDay()
    let list = try #require(day.read(0, failing: failing).list)
    let whole = try day.shown(0).list

    #expect(list.unread == unread(failing))
    #expect(rowLines(of: list) == [
        "9:10:30–10:00:30 entry Acme work",
        "10:00:30–10:10:30 entry Acme break",
        "10:10:30–10:40:30 entry Acme work",
        "10:40:30–11:10:30 entry Globex meeting",
        "11:34:30–12:10:30 entry Acme work",
    ])
    // Read whole, the same day has every other kind of row.
    let kinds = Set(rowLines(of: whole).map { String($0.split(separator: " ")[1]) })
    #expect(kinds == ["off", "entry", "meeting", "running", "break", "free", "planned"])
}

@Test(arguments: [DayReadPart.plan, .timeline])
func `yesterday's entries alone leave out its plan and its meetings`(failing: DayReadPart) throws {
    let day = try SampleDay()
    let list = try #require(day.read(-1, failing: failing).list)
    let whole = try day.shown(-1).list

    #expect(list.unread == unread(failing))
    #expect(!list.rows.isEmpty)
    #expect(rowLines(of: list) == rowLines(of: whole).filter { $0.contains(" entry ") })
    #expect(rowLines(of: whole).contains { !$0.contains(" entry ") })
}

@Test(arguments: [DayReadPart.plan, .timeline])
func `a day of entries alone with no entries holds no row and no empty-day line`(failing: DayReadPart) throws {
    let tomorrow = try SampleDay(calendar: false).read(1, failing: failing)
    let desk = try Desk()
    let past = try pastRead(desk, failing: failing)

    for read in [tomorrow, past] {
        let list = try #require(read.list)
        #expect(read.outcome == "entries only")
        #expect(list.rows.isEmpty)
        #expect(list.empty == nil)
        #expect(list.unread == unread(failing))
    }
    // Read whole, the same days say nothing is planned and nothing tracked.
    #expect(try SampleDay(calendar: false).read(1, failing: nil).list?.empty == .nothingPlanned)
    #expect(try pastRead(desk, failing: nil).list?.empty == .nothingTracked)
}

// MARK: - Row ids and actions

@Test(arguments: [DayReadPart.plan, .timeline])
func `with no running block the entries alone have the timeline's entry row ids`(failing: DayReadPart) throws {
    let read = try SampleDay().read(-1, failing: failing)
    let (desk, events) = try busyMonday()
    let monday = try DeskDay(desk, events)

    #expect(try #require(read.list).rows.map(\.id) == entryIDs(of: read.timeline))
    #expect(try todayRead(desk, events, failing: failing).list?.rows.map(\.id) == entryIDs(of: monday.timeline))
}

@Test(arguments: [DayReadPart.plan, .timeline])
func `with a running block the entries alone list its entries where the timeline shows the block`(
    failing: DayReadPart,
) throws {
    let day = try SampleDay()
    let read = try day.read(0, failing: failing)
    let (log, timeline) = (read.entries, read.timeline)
    let ids = try #require(read.list).rows.map(\.id)
    let running = try #require(try TimerEngine(context: day.context).runningBlock())
    let blockEntries = log.items.filter { $0.entry.block?.id == running.id }.map { "entry \($0.entry.id)" }

    #expect(!blockEntries.isEmpty)
    #expect(ids.filter { !blockEntries.contains($0) } == entryIDs(of: timeline))
    #expect(Set(ids) == Set(entryIDs(of: timeline) + blockEntries))
    #expect(timeline.items.map(\.id).contains("block \(running.id)"))
    #expect(!ids.contains("block \(running.id)"))
}

@Test(arguments: [DayReadPart.plan, .timeline])
func `an entry alone is edited and deleted as on the whole day, the running block's take a note only`(
    failing: DayReadPart,
) throws {
    // Acme 9:00–9:30, then Globex's block from 11:00, paused 11:20–11:30 and running at noon.
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(9), monday(9, 30))
    try desk.engine.start(desk.globex, minutes: 90, at: monday(11))
    try desk.engine.pause(at: monday(11, 20))
    try desk.engine.resume(at: monday(11, 30))
    let list = try #require(todayRead(desk, failing: failing).list)
    let whole = try plannedList(desk)

    #expect(rowLines(of: list) == [
        "9:00–9:30 entry Acme work", "11:00–11:20 entry Globex work", "11:30–12:00 entry Globex work",
    ])
    #expect(actions(list, on: list.rows.map(\.id)) == [
        ["edit Acme 9:00", "none", "delete Acme 9:00", "delete Acme 9:00"],
        ["edit Globex 11:00", "none", "none", "none"],
        ["edit Globex 11:30", "none", "none", "none"],
    ])
    // On the whole day the Acme entry does the same, and the block in place of the others does nothing.
    let acme = try listRow(list, "9:00–9:30 entry Acme work").id
    #expect(actions(whole, on: [acme]) == actions(list, on: [acme]))
    let block = try #require(rowLines(of: whole).first { $0.contains(" running Globex") })
    #expect(try intentLines(whole, on: block) == ["none", "none", "none"])
    #expect(list.entryToLog(on: acme)?.start == monday(9))
    #expect(list.rows.allSatisfy { list.meetingOffer(on: $0) == nil && list.attendance(.remove, on: $0.id) == nil })
}
