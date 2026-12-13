@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #185: what a meeting he is not going to frees, on the sample
// workspaces of ``Desk`` on Monday 7 December 2026 in Prague: the plan, the
// due block, the panel's footer, the summary, "not tracked" and the menu
// bar's untracked count. Every title is invented.

/// Acme retro from 10:00 to 11:00, a meeting that does not repeat.
private let retro = calendarEvent("Acme retro", monday(10), monday(11))

/// Monday's meetings among `events` on `desk`, with the marks kept in
/// `kept`, the meetings `desk` tracks never skipped.
private func markedDay(_ desk: Desk, _ events: [CalendarEvent], kept: ModelContext) throws -> MeetingDay {
    try MeetingDay(
        monday(12), in: prague, events: events, choices: desk.calendars,
        skips: MeetingSkips(marksIn: kept, for: events, trackedIn: desk.context),
    )
}

/// The retro marked "Not going" on `desk`'s Monday, the mark kept in a new local store.
private func skippedRetro(_ desk: Desk, also events: [CalendarEvent] = []) throws -> MeetingDay {
    let kept = try localCalendarContext()
    try Attendance.notGoing.apply(to: retro, in: kept)
    return try markedDay(desk, [retro] + events, kept: kept)
}

// MARK: - The plan

@Test func `a block over a skipped meeting is accepted, and over the same meeting counted it is refused`() throws {
    let desk = try Desk()
    let skipped = try skippedRetro(desk)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(10), monday(11))))) {
        try desk.add(desk.acme, monday(10), 60, on: desk.day([retro]))
    }
    let block = try desk.add(desk.acme, monday(9, 30), 90, on: skipped)

    let plan = try desk.dayPlan(skipped, at: morning)
    #expect(plan.obstacle(for: block) == nil)
    #expect(blockLines(plan.blocks) == ["Acme 9:30+90"])
    #expect(plan.gaps(in: mondayWorkingDay) == [stretch(monday(9), monday(9, 30)), stretch(monday(11), monday(17))])
}

@Test func `taking back a meeting under a planned block puts it in the block's way, as a new meeting does`() throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let review = calendarEvent("Acme review", monday(13, 30), monday(14, 30))
    try Attendance.notGoing.apply(to: review, in: kept)
    let block = try desk.add(desk.acme, monday(13), 60, on: markedDay(desk, [review], kept: kept))

    try Attendance.goingAfterAll.apply(to: review, in: kept)

    let plan = try desk.dayPlan(markedDay(desk, [review], kept: kept), at: monday(9))
    #expect(plan.obstacle(for: block) == .meeting(stretch(monday(13, 30), monday(14, 30))))
    // Neither moved nor cut, as with a meeting newly in the calendar.
    #expect(blockLines(plan.blocks) == ["Acme 13:00+60"])
    #expect(try blockLines(blocks(desk.context)) == ["Acme 13:00+60"])
}

@Test func `the summary counts no skipped meeting among the meetings, and its time is unplanned`() throws {
    let desk = try Desk()
    let sync = calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects)

    let counted = try PlanningDay(desk.day([retro, sync]), workingHours: nineToFive, in: desk.context, now: morning)
    let skippedDay = try skippedRetro(desk, also: [sync])
    let skipped = try PlanningDay(skippedDay, workingHours: nineToFive, in: desk.context, now: morning)

    #expect(try counted.summary().meetings == mins(90))
    #expect(try skipped.summary().meetings == mins(30))
    #expect(try skipped.summary().unplanned == mins(480 - 30))
    #expect(skipped.plan.day.skipped.map(\.title) == ["Acme retro"])
}

// MARK: - A due block

@Test func `a block due during a skipped meeting is announced at its start, not held to the meeting's end`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 60)

    func duePlan(_ day: MeetingDay, at now: Date) throws -> DuePlan {
        try DuePlan(DayOff(day, in: desk.context, now: now, calendar: prague), in: desk.context, calendar: prague)
    }
    let held = try duePlan(desk.day([retro], on: monday(9)), at: monday(9))
    let skipped = try skippedRetro(desk)
    let free = try duePlan(skipped, at: monday(9))

    #expect(held.announcements.map(\.date) == [monday(11)])
    #expect(free.announcements.map(\.date) == [monday(10, 15)])
    // At its start, the sound plays at once.
    #expect(try duePlan(skipped, at: monday(10, 15)).isAnnounced(since: monday(10, 14)))
    #expect(try !duePlan(desk.day([retro], on: monday(9)), at: monday(10, 15)).isAnnounced(since: monday(10, 14)))
}

// MARK: - The panel

@Test func `a skipped meeting is never the next meeting, and leaves the time free in Nothing running`() throws {
    let desk = try Desk()
    let planning = calendarEvent("Globex planning", monday(11), monday(12), in: globexProjects)
    let day = try skippedRetro(desk, also: [planning])

    #expect(day.nextMeeting(after: monday(9))?.title == "Globex planning")
    #expect(day.freeTime(at: monday(10, 30)) == .until(monday(11)))
    #expect(FooterNext(at: monday(9), while: .working, meetings: day, planned: nil) == .meeting(planning))
    #expect(day.meeting(startingInBlockFrom: monday(9, 45), minutes: 60) == nil)
}

// MARK: - Not tracked and the untracked count

@Test func `a skipped past meeting loses not tracked, is offered as no entry, and leaves the count as it was`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(8), monday(9))
    let now = monday(12)
    let counted = desk.day([retro])
    let skipped = try skippedRetro(desk)

    func meetingItem(_ day: MeetingDay) throws -> DayTimeline.Item {
        let timeline = try DayTimeline(
            day: now, entries: DayLog(day: now, in: desk.context, now: now, calendar: prague).items, meetings: day,
            choices: desk.calendars, in: desk.context, now: now, calendar: prague,
        )
        return try #require(timeline.items.first { item in
            if case .meeting = item.kind {
                true
            } else {
                false
            }
        })
    }
    let before = try MenuBarLabel.untrackedStart(in: desk.context, appStart: monday(7), now: now, calendar: prague)

    let notTracked = try meetingItem(counted)
    let free = try meetingItem(skipped)

    #expect(notTracked.isNotTracked)
    #expect(notTracked.offer?.step == .add)
    #expect(!free.isNotTracked)
    #expect(free.isSkipped)
    #expect(free.offer == nil)
    #expect(try MeetingOffers(TimeOffDay(skipped, in: desk.context), in: desk.context, now: now).offers.isEmpty)
    let after = try MenuBarLabel.untrackedStart(in: desk.context, appStart: monday(7), now: now, calendar: prague)
    #expect(before == monday(9))
    #expect(after == before)
    let idle = TimerStatus(state: .idle, plannedEnd: nil, blockTimeLeft: nil, breakTimeLeft: nil)
    #expect(MenuBarLabel(status: idle, workspace: nil, untrackedSince: after, at: now) == .idle(untracked: "3:00"))
    #expect(try entries(desk.context).count == 1)
}
