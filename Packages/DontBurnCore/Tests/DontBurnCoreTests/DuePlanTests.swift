@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #134: today's plan as the app offers and announces it, read in Prague
// on Monday 7 December 2026 on the sample workspaces of ``Desk``, with the
// Acme calendar in Acme and the Globex calendar in Globex. Blocks are planned
// at 8:00 around ``mondayMeetings`` unless a test stores one past the plan's
// checks, as a meeting added later leaves one. Every title is invented.

/// Today's plan at `now`, with `events` in the desk's two calendars and the
/// time off of the store.
private func duePlan(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date) throws -> DuePlan {
    try DuePlan(dayOff(desk, events, at: now), in: desk.context, calendar: prague)
}

/// Each announcement as `workspace hour:minute`, its moment on Prague's clock.
private func announcementLines(_ alerts: [DueBlockAlert]) -> [String] {
    alerts.map { alert in
        let clock = prague.dateComponents([.hour, .minute, .second], from: alert.date)
        let second = clock.second.map { $0 == 0 ? "" : String(format: ":%02ld", $0) } ?? ""
        return "\(alert.workspace) \(clock.hour ?? 0):\(String(format: "%02ld", clock.minute ?? 0))\(second)"
    }
}

/// What a notification's Start does, as a line: `start Acme 11:00+60`,
/// `takeBreak 30`, `notDue` or `outOfOffice Globex`.
private func startLine(_ start: DuePlan.AlertStart) -> String {
    switch start {
    case let .start(block): "start \(blockLine(block))"
    case let .takeBreak(plannedBreak): "takeBreak \(plannedBreak.plannedMinutes)"
    case .notDue: "notDue"
    case let .outOfOffice(workspace): "outOfOffice \(workspace.name)"
    }
}

/// An Acme meeting from `start` to `end`, titled `title`.
private func acmeMeeting(_ title: String, _ start: Date, _ end: Date) -> CalendarEvent {
    calendarEvent(title, start, end)
}

// MARK: - What is offered

@Test func `the block due is offered first, else the next one, and none after the last`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)
    try desk.add(desk.globex, monday(15), 45)

    #expect(try duePlan(desk, at: monday(9)).offered.map(blockLine) == "Acme 11:30+60")
    #expect(try duePlan(desk, at: monday(11, 30)).offered.map(blockLine) == "Acme 11:30+60")
    #expect(try duePlan(desk, at: monday(12, 29)).offered.map(blockLine) == "Acme 11:30+60")
    // Missed at its end, so the next one is offered.
    #expect(try duePlan(desk, at: monday(12, 30)).offered.map(blockLine) == "Globex 15:00+45")
    #expect(try duePlan(desk, at: monday(15, 44)).offered.map(blockLine) == "Globex 15:00+45")
    #expect(try duePlan(desk, at: monday(15, 45)).offered == nil)
}

@Test func `only today's blocks are offered, never tomorrow's, and the earliest of two due`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, tuesday(9), 60, on: meetingDay([], on: tuesday(12)))
    #expect(try duePlan(desk, at: monday(20)).offered == nil)
    #expect(try duePlan(desk, at: monday(20)).ahead.isEmpty)

    // Two that overlap, as sync can leave them: the earlier start is due.
    try desk.stored(desk.globex, monday(12, 15), 30)
    try desk.stored(desk.acme, monday(12), 60)
    #expect(try duePlan(desk, at: monday(12, 20)).offered.map(blockLine) == "Acme 12:00+60")
}

@Test func `ahead are the blocks not over yet, due or still to come, never the missed ones`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 30)
    try desk.add(desk.acme, monday(11, 30), 60)
    try desk.add(desk.globex, monday(15), 45)

    #expect(try blockLines(duePlan(desk, at: monday(12)).ahead) == ["Acme 11:30+60", "Globex 15:00+45"])
    #expect(try blockLines(duePlan(desk, at: monday(8)).ahead).count == 3)
    #expect(try duePlan(desk, at: monday(16)).ahead.isEmpty)
}

@Test func `the panel offers the block only with nothing running, a workspace, and a day that is not quiet`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let plan = try duePlan(desk, at: monday(11, 40))

    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: true) == .block(acme))
    #expect(plan.panelOffer(isRunning: true, hasWorkspaces: true) == nil)
    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: false) == nil)

    try desk.timeOff.takeDayOff(monday(11), in: prague, for: nil)
    let quiet = try duePlan(desk, at: monday(11, 40))
    #expect(try dayOff(desk, at: monday(11, 40)).isQuiet)
    #expect(quiet.panelOffer(isRunning: false, hasWorkspaces: true) == nil)
    // The plan itself still holds it.
    #expect(quiet.offered.map(blockLine) == "Acme 11:30+60")
}

@Test func `with no planned block nothing is offered, listed or announced`() throws {
    let desk = try Desk()
    let plan = try duePlan(desk, [acmeMeeting("Acme weekly", monday(10), monday(11))], at: monday(9))

    #expect(plan.offered == nil)
    #expect(plan.ahead.isEmpty)
    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: true) == nil)
    #expect(plan.announcements.isEmpty)
    #expect(plan.alerts(notifying: .standard).isEmpty)
    #expect(!plan.isAnnounced(since: monday(8)))
    #expect(plan.nextChange(after: monday(9)) == nil)
}

// MARK: - When a block is announced

@Test func `a block is announced at its planned start, by moment, with its workspace and its planned time`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(15), 45)
    let acme = try desk.add(desk.acme, monday(11, 30), 60)

    let plan = try duePlan(desk, at: monday(9))
    #expect(announcementLines(plan.announcements) == ["Acme 11:30", "Globex 15:00"])
    #expect(plan.announcements.first == DueBlockAlert(
        block: acme.id, date: monday(11, 30), workspace: "Acme", planned: stretch(monday(11, 30), monday(12, 30)),
    ))
}

@Test func `a start inside a meeting is announced at its end, and a start at a meeting's end at once`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 60)
    try desk.stored(desk.globex, monday(14), 30)
    try desk.stored(desk.personal, monday(16), 30)
    let events = [
        acmeMeeting("Acme weekly", monday(10), monday(11)),
        // A meeting's start is busy.
        calendarEvent("Globex sync", monday(14), monday(14, 10), in: globexProjects),
        // A meeting's end is free.
        acmeMeeting("Acme retro", monday(15, 30), monday(16)),
    ]

    let plan = try duePlan(desk, events, at: monday(9))
    #expect(announcementLines(plan.announcements) == ["Acme 11:00", "Globex 14:10", "Personal 16:00"])
}

@Test func `meetings that touch or overlap hold the announcement to the end of them all`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 90)
    let touching = [
        acmeMeeting("Acme stand-up", monday(10), monday(10, 30)),
        calendarEvent("Globex planning", monday(10, 30), monday(11), in: globexProjects),
    ]
    let overlapping = [
        acmeMeeting("Acme stand-up", monday(10), monday(10, 30)),
        acmeMeeting("Acme review", monday(10, 20), monday(11, 10)),
    ]
    let apart = [
        acmeMeeting("Acme stand-up", monday(10), monday(10, 30)),
        acmeMeeting("Acme review", monday(10, 35), monday(11, 10)),
    ]

    #expect(try announcementLines(duePlan(desk, touching, at: monday(9)).announcements) == ["Acme 11:00"])
    #expect(try announcementLines(duePlan(desk, overlapping, at: monday(9)).announcements) == ["Acme 11:10"])
    // Free from 10:30, so it is announced then, though another meeting follows.
    #expect(try announcementLines(duePlan(desk, apart, at: monday(9)).announcements) == ["Acme 10:30"])
}

@Test func `a block the meetings cover to its end, or past it, is never announced`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 45)
    try desk.stored(desk.globex, monday(13), 30)
    let events = [
        acmeMeeting("Acme weekly", monday(10), monday(11)),
        calendarEvent("Globex all hands", monday(12, 45), monday(14), in: globexProjects),
    ]

    let plan = try duePlan(desk, events, at: monday(9))
    #expect(plan.announcements.isEmpty)
    #expect(plan.alerts(notifying: .standard).isEmpty)
    // Both are still offered and due during their meetings.
    #expect(try duePlan(desk, events, at: monday(10, 30)).offered.map(blockLine) == "Acme 10:15+45")
}

@Test func `a meeting that does not count, declined or in a calendar not counted, holds nothing`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 60)
    let declined = calendarEvent("Acme weekly", monday(10), monday(11), answer: .declined)
    let elsewhere = calendarEvent("Book club", monday(10), monday(11), in: "sample-other")

    #expect(try announcementLines(duePlan(desk, [declined], at: monday(9)).announcements) == ["Acme 10:15"])
    #expect(try announcementLines(duePlan(desk, [elsewhere], at: monday(9)).announcements) == ["Acme 10:15"])
}

@Test func `nothing is announced on a quiet day, but a part of the day off leaves the rest announced`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)
    try desk.add(desk.globex, monday(15), 45)
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects, key: "globex-morning")

    #expect(try announcementLines(duePlan(desk, [globexMorning], at: monday(9)).announcements)
        == ["Acme 11:30", "Globex 15:00"])
    #expect(try duePlan(desk, [acmeAllDay, globexAllDay], at: monday(9)).announcements.isEmpty)
    try desk.timeOff.takeDayOff(monday(9), in: prague, for: nil)
    #expect(try duePlan(desk, at: monday(9)).announcements.isEmpty)
}

@Test func `a block whose project's time is no longer tracked is never announced, one with no project is`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    // A project whose time is not tracked cannot be planned, so it stops being tracked afterwards.
    try desk.planner.add(desk.acme, at: monday(11, 30), minutes: 30, project: issueDesk.mobileApp,
                         on: mondayMeetings, now: morning)
    try desk.planner.add(desk.acme, at: monday(12), minutes: 30, project: issueDesk.webShop,
                         on: mondayMeetings, now: morning)
    try desk.add(desk.globex, monday(15), 45)
    issueDesk.mobileApp.isTimeTracked = false
    try desk.context.save()

    let plan = try duePlan(desk, at: monday(9))
    #expect(announcementLines(plan.announcements) == ["Acme 12:00", "Globex 15:00"])
    #expect(try duePlan(desk, at: monday(11, 29)).alerts(notifying: .standard).count == 2)
    #expect(try !duePlan(desk, at: monday(11, 30)).isAnnounced(since: monday(11, 29)))
    // It is still offered: the panel may show it.
    #expect(try duePlan(desk, at: monday(11, 40)).offered.map(blockLine) == "Acme 11:30+30")
}

@Test func `a block whose workspace is off at its moment is not announced, and is once he works anyway`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12), 30)
    try desk.add(desk.globex, monday(15), 45)
    // Globex is off from 9:00 to 13:00, so its block at 12:00 is quiet, even
    // though it is still due after 13:00.
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects, key: "globex-morning")

    #expect(try announcementLines(duePlan(desk, [globexMorning], at: monday(9)).announcements) == ["Globex 15:00"])

    let off = try dayOff(desk, [globexMorning], at: monday(10))
    for mark in off.marksWorkedAnyway(byStarting: desk.globex.id) {
        try desk.timeOff.markWorkedAnyway(mark)
    }
    #expect(try announcementLines(duePlan(desk, [globexMorning], at: monday(10)).announcements)
        == ["Globex 12:00", "Globex 15:00"])
}

@Test func `a block after an Out of office over the working day is not announced, and its Start asks first`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(18), 30)
    try desk.add(desk.globex, monday(15), 45)
    // Acme is off from 8:00 to 17:30, over the working day of 9:00 to 17:00,
    // so it is off all day, even once the entry is over.
    let acmeDay = outOfOffice(monday(8), monday(17, 30), key: "acme-day")
    #expect(try dayOff(desk, [acmeDay], at: monday(17, 45)).off(desk.acme.id) == .allDay)

    #expect(try announcementLines(duePlan(desk, [acmeDay], at: monday(9)).announcements) == ["Globex 15:00"])
    #expect(try duePlan(desk, [acmeDay], at: monday(17, 45)).alerts(notifying: .standard).isEmpty)
    #expect(try !duePlan(desk, [acmeDay], at: monday(18)).isAnnounced(since: monday(17, 59)))
    #expect(try startLine(duePlan(desk, [acmeDay], at: monday(18, 5)).start(fromAlertOf: acme.id))
        == "outOfOffice Acme")
    // Still offered, so the panel shows it.
    #expect(try duePlan(desk, [acmeDay], at: monday(18, 5)).offered.map(blockLine) == "Acme 18:00+30")

    let off = try dayOff(desk, [acmeDay], at: monday(17, 45))
    for mark in off.marksWorkedAnyway(byStarting: desk.acme.id) {
        try desk.timeOff.markWorkedAnyway(mark)
    }
    #expect(try announcementLines(duePlan(desk, [acmeDay], at: monday(17, 45)).announcements)
        == ["Globex 15:00", "Acme 18:00"])
}

@Test func `a block after an Out of office over part of the working day is announced, and Start starts it`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(18), 30)
    // Acme is off from 8:00 to 16:30, so for part of the working day only.
    let acmeMost = outOfOffice(monday(8), monday(16, 30), key: "acme-most")
    #expect(try dayOff(desk, [acmeMost], at: monday(9)).off(desk.acme.id) == .until(monday(16, 30)))

    #expect(try announcementLines(duePlan(desk, [acmeMost], at: monday(9)).announcements) == ["Acme 18:00"])
    #expect(try duePlan(desk, [acmeMost], at: monday(18)).isAnnounced(since: monday(17, 59)))
    #expect(try startLine(duePlan(desk, [acmeMost], at: monday(18, 5)).start(fromAlertOf: acme.id))
        == "start Acme 18:00+30")
}

@Test func `a block moved later is announced at its new time, and one removed or started not at all`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 30)
    let globex = try desk.add(desk.globex, monday(15), 45)

    try desk.planner.move(acme, to: monday(12, 30), on: mondayMeetings, now: monday(11))
    #expect(try announcementLines(duePlan(desk, at: monday(11)).announcements) == ["Acme 12:30", "Globex 15:00"])

    try desk.planner.remove(globex)
    try desk.engine.start(planned: acme, at: monday(12, 31))
    #expect(try duePlan(desk, at: monday(12, 31)).announcements.isEmpty)
}

// MARK: - The notifications and the sound

@Test func `the notifications waiting are the announcements still ahead, only while that switch is on`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)
    try desk.add(desk.globex, monday(15), 45)
    let plan = try duePlan(desk, at: monday(11, 30))

    #expect(announcementLines(plan.alerts(notifying: .standard)) == ["Globex 15:00"])
    #expect(try announcementLines(duePlan(desk, at: monday(11, 29)).alerts(notifying: .standard))
        == ["Acme 11:30", "Globex 15:00"])
    let soundOnly = AlertSettings(notifications: [.blockEnd, .breakEnd], sounds: [.plannedBlockDue])
    #expect(plan.alerts(notifying: soundOnly).isEmpty)
    #expect(try duePlan(desk, at: monday(9)).alerts(notifying: AlertSettings(notifications: [], sounds: [])).isEmpty)
}

@Test(arguments: [
    // (since, now, announced): its moment must lie after the last settle, by now, and at most 60 s back.
    (monday(11, 29), monday(11, 30), true),
    (monday(11, 29), local(12, 7, 11, 30, second: 59), true),
    (monday(11, 29), monday(11, 31), false),
    (monday(11, 30), local(12, 7, 11, 30, second: 20), false),
    (monday(11, 25), monday(11, 29), false),
])
func `a block is announced once, between two settles, and not when its moment is a minute or more back`(
    since: Date, now: Date, announced: Bool,
) throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)

    #expect(try duePlan(desk, at: now).isAnnounced(since: since) == announced)
}

@Test func `a block no longer due by now, or started meanwhile, plays no sound`() throws {
    let desk = try Desk()
    // Held by the meeting to 10:59:30, half a minute before its end.
    try desk.stored(desk.acme, monday(10, 15), 45)
    let review = acmeMeeting("Acme review", monday(10), local(12, 7, 10, 59, second: 30))
    #expect(try announcementLines(duePlan(desk, [review], at: monday(9)).announcements) == ["Acme 10:59:30"])
    #expect(try duePlan(desk, [review], at: local(12, 7, 10, 59, second: 40)).isAnnounced(since: monday(10, 59)))
    #expect(try !duePlan(desk, [review], at: local(12, 7, 11, 0, second: 10)).isAnnounced(since: monday(10, 59)))

    let started = try desk.add(desk.globex, monday(15), 45)
    try desk.engine.start(planned: started, at: monday(15))
    #expect(try !duePlan(desk, at: local(12, 7, 15, 0, second: 5)).isAnnounced(since: monday(14, 59)))
}

@Test func `the next change is a block's start, end, announcement or a minute it loses, none after the last`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 60)
    try desk.add(desk.globex, monday(15), 45)
    let events = [acmeMeeting("Acme weekly", monday(10), monday(11))]
    // He sits in the Acme weekly, so Acme's due block keeps its length. Globex's is due after a pause of
    // more than 30 minutes, so from 15:00 it runs a minute less for each minute it starts later.
    try insert(desk.context, desk.acme, monday(10), monday(11), kind: .meeting, source: .calendar)
    let moments = [monday(9), monday(10, 15), monday(11), monday(11, 15), monday(15), monday(15, 1)]
    for (moment, next) in zip(moments, moments.dropFirst()) {
        #expect(try duePlan(desk, events, at: moment).nextChange(after: moment) == next, "\(onClock(moment))")
    }
    #expect(try duePlan(desk, events, at: monday(15, 45)).nextChange(after: monday(15, 45)) == nil)
}

// MARK: - A notification's Start

@Test func `a notification's Start starts the block only while it is still planned and due`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)

    #expect(try startLine(duePlan(desk, at: monday(11, 40)).start(fromAlertOf: acme.id)) == "start Acme 11:30+60")
    // Before its start, and from its end on.
    #expect(try startLine(duePlan(desk, at: monday(11, 29)).start(fromAlertOf: acme.id)) == "notDue")
    #expect(try startLine(duePlan(desk, at: monday(12, 30)).start(fromAlertOf: acme.id)) == "notDue")
    #expect(try startLine(duePlan(desk, at: monday(11, 40)).start(fromAlertOf: UUID())) == "notDue")
}

@Test func `a notification's Start starts nothing for a block moved, removed or started meanwhile`() throws {
    let desk = try Desk()
    let moved = try desk.add(desk.acme, monday(11, 30), 30)
    let removed = try desk.add(desk.globex, monday(12, 30), 30)
    let started = try desk.add(desk.personal, monday(15), 30)

    try desk.planner.move(moved, to: monday(13), on: mondayMeetings, now: monday(11, 35))
    #expect(try startLine(duePlan(desk, at: monday(11, 40)).start(fromAlertOf: moved.id)) == "notDue")

    let removedID = removed.id
    try desk.planner.remove(removed)
    #expect(try startLine(duePlan(desk, at: monday(12, 40)).start(fromAlertOf: removedID)) == "notDue")

    try desk.engine.start(planned: started, at: monday(15, 1))
    #expect(try startLine(duePlan(desk, at: monday(15, 2)).start(fromAlertOf: started.id)) == "notDue")
}

@Test func `a notification's Start starts nothing while the block's workspace is off now or all day`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let globex = try desk.add(desk.globex, monday(15), 45)
    let events = [outOfOffice(monday(11, 35), monday(13)), outOfOffice(monday(16), monday(17), in: globexProjects)]

    #expect(try startLine(duePlan(desk, events, at: monday(11, 40)).start(fromAlertOf: acme.id)) == "outOfOffice Acme")
    // Off only later today, its start does not ask.
    #expect(try startLine(duePlan(desk, events, at: monday(15, 10)).start(fromAlertOf: globex.id))
        == "start Globex 15:00+45")
    try desk.timeOff.takeDayOff(monday(9), in: prague, for: desk.globex)
    #expect(try startLine(duePlan(desk, events, at: monday(15, 10)).start(fromAlertOf: globex.id))
        == "outOfOffice Globex")
}
