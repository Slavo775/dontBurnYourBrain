@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: today's planned breaks as the app offers and announces them,
// read in Prague on Monday 7 December 2026 on the sample workspaces of
// ``Desk``, with the Acme calendar in Acme and the Globex calendar in Globex.
// Breaks are planned at 8:00 around ``mondayMeetings``. Every title is invented.

/// Today's plan at `now`, with `events` in the desk's two calendars and the
/// time off of the store.
private func duePlan(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date) throws -> DuePlan {
    try DuePlan(dayOff(desk, events, at: now), in: desk.context, calendar: prague)
}

/// Each announcement as `break hour:minute` for a break, `workspace
/// hour:minute` for a block, its moment on Prague's clock.
private func itemAnnouncementLines(_ alerts: [DueBlockAlert]) -> [String] {
    alerts.map { alert in
        let clock = prague.dateComponents([.hour, .minute], from: alert.date)
        let time = "\(clock.hour ?? 0):\(String(format: "%02ld", clock.minute ?? 0))"
        return alert.isBreak ? "break \(time)" : "\(alert.workspace) \(time)"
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

@Test func `the panel offers the item due, the earliest first, else the next, never a started break`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.add(desk.acme, monday(15), 45)

    #expect(try itemLine(duePlan(desk, at: monday(9)).offeredItem) == "Lunch 12:00+60")
    // The command bar offers blocks only.
    #expect(try duePlan(desk, at: monday(9)).offered.map(blockLine) == "Acme 15:00+45")
    #expect(try itemLine(duePlan(desk, at: monday(12, 5)).offeredItem) == "Lunch 12:00+60")
    // Over and never started: neither due nor missed, and the next item is offered.
    #expect(try itemLine(duePlan(desk, at: monday(13)).offeredItem) == "Acme 15:00+45")

    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))
    #expect(try itemLine(duePlan(desk, at: monday(12, 6)).offeredItem) == "Acme 15:00+45")
    #expect(try duePlan(desk, at: monday(12, 6)).breaksAhead.isEmpty)

    // A block stored over a break that is due, as sync can leave it: the earlier start is offered.
    try desk.storedBreak(monday(16), 30, "Walk")
    try desk.stored(desk.globex, monday(16, 10), 30)
    #expect(try itemLine(duePlan(desk, at: monday(16, 15)).offeredItem) == "Walk 16:00+30")
}

@Test func `the panel offers a break only with nothing running, a workspace and a day not quiet`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    let plan = try duePlan(desk, at: monday(12, 5))

    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: true) == .plannedBreak(lunch))
    #expect(plan.panelOffer(isRunning: true, hasWorkspaces: true) == nil)
    #expect(plan.panelOffer(isRunning: false, hasWorkspaces: false) == nil)

    try desk.timeOff.takeDayOff(monday(9), in: prague, for: nil)
    let quiet = try duePlan(desk, at: monday(12, 5))
    #expect(quiet.panelOffer(isRunning: false, hasWorkspaces: true) == nil)
    // The expanded panel's Today still lists it, and the plan still offers it.
    #expect(breakLines(quiet.breaksAhead) == ["Lunch 12:00+60"])
    #expect(itemLine(quiet.offeredItem) == "Lunch 12:00+60")
}

@Test func `a break is announced at its start as a break, named by its time only, and held by a meeting`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    try desk.add(desk.acme, monday(15), 45)

    let plan = try duePlan(desk, at: monday(9))
    #expect(itemAnnouncementLines(plan.announcements) == ["break 12:00", "Acme 15:00"])
    #expect(plan.announcements.first == DueBlockAlert(
        block: lunch.id, date: monday(12), workspace: "", planned: stretch(monday(12), monday(13)), isBreak: true,
    ))

    // A meeting from 12:00 holds it to the meeting's end, while it is still due then.
    let standup = calendarEvent("Acme standup", monday(11, 45), monday(12, 30))
    #expect(try itemAnnouncementLines(duePlan(desk, [standup], at: monday(9)).announcements)
        == ["break 12:30", "Acme 15:00"])
    // A meeting over the whole break leaves it unannounced.
    let review = calendarEvent("Acme review", monday(11, 45), monday(13))
    #expect(try itemAnnouncementLines(duePlan(desk, [review], at: monday(9)).announcements) == ["Acme 15:00"])
}

@Test func `a break is not announced on a quiet day, on a day off for everyone, or once started`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    // One workspace off over the break's time: the break names none, so it is announced.
    let acmeMidday = outOfOffice(monday(11), monday(14), key: "acme-midday")
    #expect(try itemAnnouncementLines(duePlan(desk, [acmeMidday], at: monday(9)).announcements) == ["break 12:00"])
    // Every workspace with a calendar off all day makes the day quiet.
    #expect(try duePlan(desk, [acmeAllDay, globexAllDay], at: monday(9)).announcements.isEmpty)

    _ = try desk.engine.start(plannedBreak: lunch, at: monday(11, 50))
    #expect(try duePlan(desk, at: monday(9)).announcements.isEmpty)

    let walk = try desk.addBreak(monday(16), 30, "Walk")
    #expect(try itemAnnouncementLines(duePlan(desk, at: monday(9)).announcements) == ["break 16:00"])
    try desk.timeOff.takeDayOff(monday(9), in: prague, for: nil)
    #expect(try duePlan(desk, at: monday(9)).announcements.isEmpty)
    // The plan keeps it all the same.
    #expect(try breakLines(duePlan(desk, at: monday(9)).plan.breaks) == ["Lunch 12:00+60 started", "Walk 16:00+30"])
    #expect(walk.state == .planned)
}

@Test func `a break never started stays on the plan after its end, neither due nor missed nor announced`() throws {
    let desk = try Desk()
    try desk.addBreak(monday(12), 60)
    let after = try duePlan(desk, at: monday(13, 5))

    #expect(breakLines(after.plan.breaks) == ["Lunch 12:00+60"])
    #expect(after.offeredItem == nil)
    #expect(after.breaksAhead.isEmpty)
    #expect(after.alerts(notifying: .standard).isEmpty)
    #expect(!after.isAnnounced(since: monday(13)))
    #expect(after.nextChange(after: monday(13, 5)) == nil)
    #expect(try !PlannedItem.plannedBreak(#require(after.plan.breaks.first)).isMissed(at: monday(13, 5)))
}

@Test func `a break's notification waits while its switch is on, and its sound plays at its moment`() throws {
    let desk = try Desk()
    try desk.addBreak(monday(12), 60)

    #expect(try itemAnnouncementLines(duePlan(desk, at: monday(11)).alerts(notifying: .standard)) == ["break 12:00"])
    let off = AlertSettings(notifications: [.blockEnd, .breakEnd], sounds: [.plannedBlockDue])
    #expect(try duePlan(desk, at: monday(11)).alerts(notifying: off).isEmpty)
    #expect(try duePlan(desk, at: monday(12)).isAnnounced(since: monday(11, 59)))
    #expect(try !duePlan(desk, at: monday(12, 2)).isAnnounced(since: monday(12, 1)))
}

@Test func `the next change counts a break's start and end, and a started break's no more`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)

    #expect(try duePlan(desk, at: monday(9)).nextChange(after: monday(9)) == monday(12))
    #expect(try duePlan(desk, at: monday(12)).nextChange(after: monday(12)) == monday(13))
    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))
    #expect(try duePlan(desk, at: monday(12, 5)).nextChange(after: monday(12, 5)) == nil)
}

@Test func `a break's notification Start takes it only while it is planned, due and never started`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    let walk = try desk.addBreak(monday(16), 30, "Walk")

    #expect(try startLine(duePlan(desk, at: monday(12, 5)).start(fromAlertOf: lunch.id)) == "takeBreak 60")
    #expect(try startLine(duePlan(desk, at: monday(11, 59)).start(fromAlertOf: lunch.id)) == "notDue")
    #expect(try startLine(duePlan(desk, at: monday(13)).start(fromAlertOf: lunch.id)) == "notDue")

    _ = try desk.engine.start(plannedBreak: lunch, at: monday(12, 5))
    #expect(try startLine(duePlan(desk, at: monday(12, 6)).start(fromAlertOf: lunch.id)) == "notDue")

    let walkID = walk.id
    try desk.planner.remove(walk)
    #expect(try startLine(duePlan(desk, at: monday(16, 5)).start(fromAlertOf: walkID)) == "notDue")
}
