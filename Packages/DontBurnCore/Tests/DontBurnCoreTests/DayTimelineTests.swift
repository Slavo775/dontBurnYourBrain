@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #128: one day as a timeline, with its meetings, its entries and the
// running block, read in Prague on Monday 7 December 2026.

/// The timeline of the Prague day that holds `day`, read from `desk` at
/// `now`, with that day's entries and `meetings`.
private func timeline(
    _ desk: Desk, on day: Date = monday(12), meetings: MeetingDay?, choices: CalendarChoices = bothCounted,
    at now: Date,
) throws -> DayTimeline {
    try DayTimeline(
        day: day, entries: DayLog(day: day, in: desk.context, now: now, calendar: prague).items,
        meetings: meetings, choices: choices, in: desk.context, now: now, calendar: prague,
    )
}

/// What `item` is and whose: "meeting Acme weekly", "entry Globex" or "block Acme".
private func kindName(_ item: DayTimeline.Item) -> String {
    switch item.kind {
    case let .meeting(meeting): "meeting \(meeting.title)"
    case let .entry(entry): "entry \(entry.entry.workspace?.name ?? "")"
    case let .runningBlock(block, _): "block \(block.workspace?.name ?? "")"
    }
}

/// The running block's status on `timeline`, or `nil` when it shows none.
private func runningStatus(_ timeline: DayTimeline) -> TimerStatus? {
    for item in timeline.items {
        if case let .runningBlock(_, status) = item.kind {
            return status
        }
    }
    return nil
}

/// A Globex block of half an hour from 8:00, ended at 8:20, and an Acme block of an
/// hour from 9:00, paused from 9:10 to 9:15, so it ends at 10:05.
private func busyMorning() throws -> Desk {
    let desk = try Desk()
    try desk.engine.start(desk.globex, minutes: 30, rhythm: .none, at: monday(8))
    try desk.engine.end(at: monday(8, 20))
    try desk.engine.start(desk.acme, minutes: 60, rhythm: .none, at: monday(9))
    try desk.engine.pause(at: monday(9, 10))
    try desk.engine.resume(at: monday(9, 15))
    return desk
}

/// Monday's meetings: Globex breakfast from 7:00 to 7:30, Acme stand-up
/// from 9:00 to 9:15, Acme weekly from 9:30 to 10:00 and Globex planning
/// from 10:00 to 11:00.
private func meetingsOnMonday(choices: CalendarChoices = bothCounted) -> MeetingDay {
    meetingDay([
        calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
        calendarEvent("Acme weekly", monday(9, 30), monday(10)),
        calendarEvent("Acme stand-up", monday(9), monday(9, 15)),
        calendarEvent("Globex breakfast", monday(7), monday(7, 30), in: globexProjects),
    ], choices: choices)
}

// MARK: - The items

@Test func `the items are in time order, by start then end, with the running block whole in place of its entries`(
) throws {
    let desk = try busyMorning()
    let counted = counting((acmeTeam, desk.acme.id), (globexProjects, desk.globex.id))

    let day = try timeline(desk, meetings: meetingsOnMonday(choices: counted), choices: counted, at: monday(9, 20))

    #expect(day.items.map(kindName) == [
        "meeting Globex breakfast", "entry Globex", "meeting Acme stand-up", "block Acme", "meeting Acme weekly",
        "meeting Globex planning",
    ])
    #expect(day.items.map(\.start) == [monday(7), monday(8), monday(9), monday(9), monday(9, 30), monday(10)])
    #expect(day.items.map(\.end) == [
        monday(7, 30), monday(8, 20), monday(9, 15), monday(10, 5), monday(10), monday(11),
    ])
    #expect(Set(day.items.map(\.id)).count == day.items.count)
}

@Test func `another block's entries stay on the timeline, and the running block's own entries do not`() throws {
    let desk = try busyMorning()

    let day = try timeline(desk, meetings: nil, at: monday(9, 20))

    #expect(day.items.map(kindName) == ["entry Globex", "block Acme"])
    #expect(day.items.map(\.workspace) == [desk.globex, desk.acme])
}

@Test func `with no meetings the timeline holds the entries and the running block alone, and an empty day nothing`(
) throws {
    let desk = try busyMorning()

    #expect(try timeline(desk, meetings: nil, at: monday(9, 20)).items.map(kindName) == ["entry Globex", "block Acme"])
    let empty = try timeline(Desk(), meetings: nil, at: monday(9, 20))
    #expect(empty.items.isEmpty)
    #expect(empty.bounds == MeetingDay.bounds(ofDayContaining: monday(12), in: prague))
}

@Test func `a meeting is in the workspace its calendar's choice names, and in none without one`() throws {
    let desk = try Desk()
    let counted = counting((acmeTeam, desk.acme.id), (globexProjects, nil))
    let gone = counting((acmeTeam, UUID()), (globexProjects, desk.globex.id))

    let named = try timeline(desk, meetings: meetingsOnMonday(choices: counted), choices: counted, at: monday(12))
    let unknown = try timeline(desk, meetings: meetingsOnMonday(choices: gone), choices: gone, at: monday(12))

    #expect(named.items.map(\.workspace) == [nil, desk.acme, desk.acme, nil])
    #expect(unknown.items.map(\.workspace) == [desk.globex, nil, nil, desk.globex])
}

@Test func `another day's meetings are left out of the timeline, and its entries stay`() throws {
    let desk = try busyMorning()
    for day in [local(12, 8, 12), local(12, 6, 12)] {
        let weekly = try #require(prague.date(bySettingHour: 9, minute: 30, second: 0, of: day))
        let meetings = meetingDay([calendarEvent("Acme weekly", weekly, weekly.addingTimeInterval(30 * 60))], on: day)

        let items = try timeline(desk, meetings: meetings, at: monday(9, 20)).items
        #expect(items.map(kindName) == ["entry Globex", "block Acme"])
    }
}

@Test func `times are clipped to the day, while a meeting keeps its whole times`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.personal, local(12, 6, 23), monday(0, 30))
    let early = calendarEvent("Globex release", local(12, 6, 23), monday(1), in: globexProjects)
    let late = calendarEvent("Acme migration", monday(23, 30), local(12, 8, 0, 30))
    let bounds = MeetingDay.bounds(ofDayContaining: monday(12), in: prague)

    let day = try timeline(desk, meetings: meetingDay([late, early]), at: monday(23, 59))

    #expect(day.items.map(kindName) == ["entry Personal", "meeting Globex release", "meeting Acme migration"])
    #expect(day.items.map(\.start) == [bounds.start, bounds.start, monday(23, 30)])
    #expect(day.items.map(\.end) == [monday(0, 30), monday(1), bounds.end])
    guard case let .meeting(first) = day.items[1].kind, case let .meeting(last) = day.items[2].kind else {
        Issue.record("the meetings are not where they belong")
        return
    }
    #expect(first == early)
    #expect(last == late)
}

// MARK: - What is ahead

@Test func `ahead are the meetings and the running block not over at the moment, never the entries`() throws {
    let desk = try busyMorning()
    let day = try timeline(desk, meetings: meetingsOnMonday(), at: monday(9, 45))

    #expect(day.ahead(of: monday(9, 45)).map(kindName) == [
        "block Acme", "meeting Acme weekly", "meeting Globex planning",
    ])
    #expect(day.ahead(of: monday(10)).map(kindName) == ["block Acme", "meeting Globex planning"])
    #expect(day.ahead(of: monday(10, 5)).map(kindName) == ["meeting Globex planning"])
    #expect(day.ahead(of: monday(11)).isEmpty)
}

// MARK: - The running block's status

@Test func `a working block's countdown is its time left, to its planned end`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, rhythm: .none, at: monday(9))

    let status = try #require(runningStatus(timeline(desk, meetings: nil, at: monday(9, 20))))

    #expect(status.state == .working)
    #expect(status.plannedEnd == monday(10))
    #expect(status.countdownLeft == TimeInterval(40 * 60))
    #expect(status.countdownLeft == status.blockTimeLeft)
}

@Test func `a paused block's time left stands still while its planned end and its item move later`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, rhythm: .none, at: monday(9))
    try desk.engine.pause(at: monday(9, 20))

    let soon = try timeline(desk, meetings: nil, at: monday(9, 30))
    let later = try timeline(desk, meetings: nil, at: monday(9, 50))

    #expect(runningStatus(soon)?.state == .paused)
    #expect(runningStatus(soon)?.plannedEnd == monday(10, 10))
    #expect(runningStatus(later)?.plannedEnd == monday(10, 30))
    #expect(runningStatus(soon)?.countdownLeft == TimeInterval(40 * 60))
    #expect(runningStatus(later)?.countdownLeft == TimeInterval(40 * 60))
    #expect(soon.items.map(\.end) == [monday(10, 10)])
    #expect(later.items.map(\.end) == [monday(10, 30)])
}

@Test func `on a break the countdown is the break's time left, and the block's end does not move`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, rhythm: .none, at: monday(9))
    try desk.engine.startBreak(minutes: 5, at: monday(9, 20))

    let day = try timeline(desk, meetings: nil, at: monday(9, 22))
    let status = try #require(runningStatus(day))

    #expect(status.state == .onBreak)
    #expect(status.countdownLeft == TimeInterval(3 * 60))
    #expect(status.countdownLeft == status.breakTimeLeft)
    #expect(status.blockTimeLeft == TimeInterval(38 * 60))
    #expect(day.items.map(\.end) == [monday(10)])
}

@Test func `the countdown is the block's time left on a break with no planned length, and nil with no block`() {
    let open = TimerStatus(state: .onBreak, plannedEnd: monday(10), blockTimeLeft: 600, breakTimeLeft: nil)

    #expect(open.countdownLeft == 600)
    #expect(TimerStatus.idle.countdownLeft == nil)
}

// MARK: - Past midnight

@Test func `a block running past midnight is clipped to the day, and keeps its real end and time left`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, at: monday(23))

    let day = try timeline(desk, meetings: nil, at: monday(23, 30))
    let status = try #require(runningStatus(day))

    #expect(day.items.map(\.start) == [monday(23)])
    #expect(day.items.map(\.end) == [local(12, 8)])
    #expect(status.plannedEnd == local(12, 8, 1))
    #expect(status.countdownLeft == TimeInterval(90 * 60))
}

@Test func `a block paused before midnight keeps its time left while its end moves past midnight`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, at: monday(23))
    try desk.engine.pause(at: monday(23, 30))

    let status = try #require(runningStatus(timeline(desk, meetings: nil, at: monday(23, 40))))

    #expect(status.state == .paused)
    #expect(status.plannedEnd == local(12, 8, 1, 10))
    #expect(status.countdownLeft == TimeInterval(90 * 60))
}

@Test func `the next day's timeline holds the block from midnight to its end, and not its entry`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, at: monday(23))

    let day = try timeline(desk, on: local(12, 8, 12), meetings: nil, at: local(12, 8, 0, 30))

    #expect(day.items.map(kindName) == ["block Acme"])
    #expect(day.items.map(\.start) == [local(12, 8)])
    #expect(day.items.map(\.end) == [local(12, 8, 1)])
    #expect(runningStatus(day)?.countdownLeft == TimeInterval(30 * 60))
}

// MARK: - Lengths

@Test func `a running block's length is its whole planned length past midnight, pauses included`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, rhythm: .none, at: monday(23))

    let running = try #require(timeline(desk, meetings: nil, at: monday(23, 30)).items.first)
    #expect(running.end == local(12, 8))
    #expect(running.length == TimeInterval(120 * 60))

    try desk.engine.pause(at: monday(23, 30))
    try desk.engine.resume(at: monday(23, 40))
    let resumed = try #require(timeline(desk, meetings: nil, at: monday(23, 45)).items.first)
    #expect(resumed.length == TimeInterval(130 * 60))
}

@Test func `a meeting's length is its whole length, and an entry's is its part of the day`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.personal, local(12, 6, 23), monday(0, 30))
    try insert(desk.context, desk.globex, monday(8), monday(8, 20))
    let late = calendarEvent("Acme migration", monday(23, 30), local(12, 8, 0, 30))

    let day = try timeline(desk, meetings: meetingDay([late]), at: monday(23, 59))

    #expect(day.items.map(kindName) == ["entry Personal", "entry Globex", "meeting Acme migration"])
    #expect(day.items.map(\.length) == [TimeInterval(30 * 60), TimeInterval(20 * 60), TimeInterval(60 * 60)])
    #expect(day.items.last?.end == local(12, 8))
}
