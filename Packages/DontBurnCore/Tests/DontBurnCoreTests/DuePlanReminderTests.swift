@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #188: a planned block that is due and not started is announced again
// every 10 minutes while nothing runs, and the menu bar shows it, until it
// is started, skipped or missed at its planned end. On Monday 7 December 2026
// in Prague, on the sample workspaces of ``Desk``, planned at 8:00, with the
// plan read as ``autoPlan(_:_:at:)`` reads it. Every title is invented.

/// The workspaces of `alerts`, in order.
private func names(_ alerts: [DueBlockAlert]) -> [String] {
    alerts.map(\.workspace)
}

/// The reminders that come at `now`, the latest settle before at `then`.
private func reminders(
    _ desk: Desk, _ events: [CalendarEvent] = [], since then: Date, at now: Date,
    timer: TimerState = .idle, skipped: Set<UUID> = [],
) throws -> [String] {
    try names(autoPlan(desk, events, at: now).reminders(since: then, timer: timer, skipped: skipped))
}

/// The workspace the menu bar shows as due at `now`, or `nil`.
private func shownDue(
    _ desk: Desk, _ events: [CalendarEvent] = [], at now: Date, timer: TimerState = .idle, skipped: Set<UUID> = [],
) throws -> String? {
    try autoPlan(desk, events, at: now).remindedBlock(timer: timer, skipped: skipped)?.workspace?.name
}

/// When the next reminder comes after `now`, on Prague's clock, or `nil`.
private func nextReminder(
    _ desk: Desk, _ events: [CalendarEvent] = [], at now: Date, timer: TimerState = .idle, skipped: Set<UUID> = [],
) throws -> String? {
    try autoPlan(desk, events, at: now).nextReminder(timer: timer, skipped: skipped).map(clockLine)
}

// MARK: - The repeat

@Test func `a due block is announced again 10 and 20 minutes after its announcement, and never at it`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 30)

    // The announcement itself is no reminder.
    #expect(try reminders(desk, since: monday(10, 59), at: monday(11)).isEmpty)
    #expect(try nextReminder(desk, at: monday(11)) == "11:10")
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10)) == ["Acme"])
    #expect(try nextReminder(desk, at: monday(11, 10)) == "11:20")
    #expect(try reminders(desk, since: monday(11, 10), at: monday(11, 20)) == ["Acme"])
    // Between two moments nothing comes.
    #expect(try reminders(desk, since: monday(11, 10), at: monday(11, 15)).isEmpty)
    // The next moment, 11:30, is its planned end, so there is none.
    #expect(try nextReminder(desk, at: monday(11, 20)) == nil)
}

@Test func `the moments lie on the grid of the announcement, however they are asked for`() {
    let alert = DueBlockAlert(
        block: UUID(), date: monday(11), workspace: "Acme", planned: stretch(monday(11), monday(12)),
    )

    #expect(DueBlockAlert.reminderInterval == 600)
    #expect(alert.reminder(after: monday(9)).map(clockLine) == "11:10")
    #expect(alert.reminder(after: monday(11)).map(clockLine) == "11:10")
    #expect(alert.reminder(after: monday(11, 9)).map(clockLine) == "11:10")
    #expect(alert.reminder(after: monday(11, 10)).map(clockLine) == "11:20")
    #expect(alert.reminder(after: local(12, 7, 11, 19, second: 59)).map(clockLine) == "11:20")
    #expect(alert.reminder(after: monday(11, 40)).map(clockLine) == "11:50")
    // 12:00 is the planned end.
    #expect(alert.reminder(after: monday(11, 50)) == nil)
    #expect(alert.reminder(after: monday(13)) == nil)
}

@Test func `only the first announcement plays the sound, the reminders are silent`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 30)

    #expect(try autoPlan(desk, at: monday(11)).isAnnounced(since: monday(10, 59)))
    #expect(try !autoPlan(desk, at: monday(11, 10)).isAnnounced(since: monday(11, 9)))
    #expect(try !autoPlan(desk, at: monday(11, 20)).isAnnounced(since: monday(11, 19)))
}

@Test func `after a sleep over several moments, one reminder comes at the wake while the block is due`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)

    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 35)) == ["Acme"])
    // Woken after its end, nothing comes.
    #expect(try reminders(desk, since: monday(11, 5), at: monday(12, 5)).isEmpty)
}

@Test func `two due blocks are each reminded of on their own grid, and the menu bar shows the earlier`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    // Overlapping, as sync can leave two.
    try desk.stored(desk.globex, monday(11, 5), 45)

    #expect(try reminders(desk, since: monday(11, 9), at: monday(11, 10)) == ["Acme"])
    #expect(try nextReminder(desk, at: monday(11, 10)) == "11:15")
    #expect(try reminders(desk, since: monday(11, 10), at: monday(11, 15)) == ["Globex"])
    #expect(try shownDue(desk, at: monday(11, 15)) == "Acme")
}

// MARK: - Skip, a start and the end

@Test func `a skipped block is reminded of no more and not shown as due, yet stays on the plan`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 30)
    let plan = try autoPlan(desk, at: monday(11, 12))

    #expect(plan.remindedBlock(timer: .idle, skipped: []) === acme)
    #expect(plan.reminded(timer: .idle, skipped: [acme.id]).isEmpty)
    #expect(plan.remindedBlock(timer: .idle, skipped: [acme.id]) == nil)
    #expect(plan.nextReminder(timer: .idle, skipped: [acme.id]) == nil)
    #expect(try reminders(desk, since: monday(11, 12), at: monday(11, 20), skipped: [acme.id]).isEmpty)
    // Another id on the list changes nothing.
    #expect(try reminders(desk, since: monday(11, 12), at: monday(11, 20), skipped: [UUID()]) == ["Acme"])
    // Still offered, and missed at its end.
    #expect(plan.offered === acme)
    #expect(try autoPlan(desk, at: monday(11, 30)).offered == nil)
}

@Test func `a block started between two reminders is reminded of no more, also once it ended`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 30)

    try desk.engine.start(planned: acme, at: monday(11, 5))
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10), timer: .working).isEmpty)
    #expect(try nextReminder(desk, at: monday(11, 10), timer: .working) == nil)
    // Even read as if nothing ran, a started block is no longer planned.
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10)).isEmpty)

    try desk.engine.end(at: monday(11, 12))
    #expect(try reminders(desk, since: monday(11, 12), at: monday(11, 20)).isEmpty)
    #expect(try shownDue(desk, at: monday(11, 20)) == nil)
}

@Test func `a block is missed at its planned end, and nothing is reminded of or shown after it`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 30)

    #expect(try shownDue(desk, at: local(12, 7, 11, 29, second: 59)) == "Acme")
    #expect(try shownDue(desk, at: monday(11, 30)) == nil)
    #expect(try reminders(desk, since: monday(11, 29), at: monday(11, 30)).isEmpty)
    #expect(try nextReminder(desk, at: monday(11, 30)) == nil)
    #expect(try reminders(desk, since: monday(11, 30), at: monday(12, 30)).isEmpty)
}

// MARK: - Only with nothing running

@Test(arguments: [TimerState.working, .paused, .onBreak, .idleBreak])
func `nothing is reminded of or shown as due while a block runs, is paused, or a break runs`(timer: TimerState) throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12), 60)

    #expect(try reminders(desk, since: monday(12, 5), at: monday(12, 10), timer: timer).isEmpty)
    #expect(try shownDue(desk, at: monday(12, 10), timer: timer) == nil)
    #expect(try nextReminder(desk, at: monday(12, 10), timer: timer) == nil)
}

@Test func `once nothing runs, the reminders pick up on the grid counted from the announcement`() throws {
    let desk = try Desk()
    // Announced at 12:00 while another block runs until 12:25.
    try desk.add(desk.globex, monday(12), 60)

    #expect(try reminders(desk, since: monday(12, 5), at: monday(12, 10), timer: .working).isEmpty)
    #expect(try reminders(desk, since: monday(12, 15), at: monday(12, 20), timer: .working).isEmpty)
    // It ran out at 12:25: shown as due at once, reminded of at 12:30, not at 12:35.
    #expect(try reminders(desk, since: monday(12, 20), at: monday(12, 25)).isEmpty)
    #expect(try shownDue(desk, at: monday(12, 25)) == "Globex")
    #expect(try nextReminder(desk, at: monday(12, 25)) == "12:30")
    #expect(try reminders(desk, since: monday(12, 25), at: monday(12, 30)) == ["Globex"])
}

// MARK: - Card #134's rules

@Test func `a meeting that holds the announcement holds the reminders and the menu bar until it ends`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 60)
    let weekly = [calendarEvent("Acme weekly", monday(10), monday(11))]

    #expect(try shownDue(desk, weekly, at: monday(10, 30)) == nil)
    #expect(try nextReminder(desk, weekly, at: monday(10, 30)) == nil)
    #expect(try reminders(desk, weekly, since: monday(10, 20), at: monday(10, 30)).isEmpty)
    // Announced at 11:00, the end of the meeting, and reminded of 10 minutes after it.
    #expect(try shownDue(desk, weekly, at: monday(11)) == "Acme")
    #expect(try nextReminder(desk, weekly, at: monday(11)) == "11:10")
    #expect(try reminders(desk, weekly, since: monday(11, 5), at: monday(11, 10)) == ["Acme"])
    // Its end at 11:15 comes before the next moment.
    #expect(try nextReminder(desk, weekly, at: monday(11, 10)) == nil)
}

@Test func `a meeting that covers a block to its end leaves it unannounced, unreminded and not shown`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10, 15), 45)
    let weekly = [calendarEvent("Acme weekly", monday(10), monday(11))]

    #expect(try shownDue(desk, weekly, at: monday(10, 40)) == nil)
    #expect(try reminders(desk, weekly, since: monday(10, 25), at: monday(10, 40)).isEmpty)
}

@Test func `on a day off nothing is reminded of or shown, also when it is taken after the announcement`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    #expect(try shownDue(desk, at: monday(11, 5)) == "Acme")

    try desk.timeOff.takeDayOff(monday(11, 5), in: prague, for: nil)
    #expect(try dayOff(desk, at: monday(11, 10)).isQuiet)
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10)).isEmpty)
    #expect(try shownDue(desk, at: monday(11, 10)) == nil)
    #expect(try nextReminder(desk, at: monday(11, 10)) == nil)
}

@Test func `a day off for the block's workspace alone, taken after the announcement, stops its reminders`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    try desk.stored(desk.globex, monday(11, 30), 60)

    try desk.timeOff.takeDayOff(monday(11, 5), in: prague, for: desk.acme)
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10)).isEmpty)
    #expect(try shownDue(desk, at: monday(11, 10)) == nil)
    // Globex is not off.
    #expect(try shownDue(desk, at: monday(11, 35)) == "Globex")
    #expect(try reminders(desk, since: monday(11, 35), at: monday(11, 40)) == ["Globex"])
}

@Test func `a block of a workspace off at its moment, or all day, is never reminded of or shown`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12), 60)
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects, key: "globex-morning")

    #expect(try shownDue(desk, [globexMorning], at: monday(12, 10)) == nil)
    #expect(try reminders(desk, [globexMorning], since: monday(12, 5), at: monday(12, 10)).isEmpty)
    #expect(try shownDue(desk, [globexAllDay], at: monday(12, 10)) == nil)
    #expect(try reminders(desk, [globexAllDay], since: monday(12, 5), at: monday(12, 10)).isEmpty)
}

@Test func `a block whose project's time is not tracked is never reminded of or shown as due`() throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    try desk.planner.add(desk.acme, at: monday(11), minutes: 60, project: issueDesk.mobileApp,
                         on: mondayMeetings, now: morning)
    issueDesk.mobileApp.isTimeTracked = false
    try desk.context.save()

    #expect(try shownDue(desk, at: monday(11, 5)) == nil)
    #expect(try reminders(desk, since: monday(11, 5), at: monday(11, 10)).isEmpty)
    #expect(try nextReminder(desk, at: monday(11, 5)) == nil)
}

@Test func `a due planned break is announced once, never reminded of, and never shown as due`() throws {
    let desk = try Desk()
    try desk.addBreak(monday(12), 60)
    let plan = try autoPlan(desk, at: monday(12, 10))

    #expect(plan.announcements.count == 1)
    #expect(plan.announcements.first?.isBreak == true)
    #expect(plan.announcements.first?.reminder(after: monday(12)) == nil)
    #expect(plan.reminded(timer: .idle, skipped: []).isEmpty)
    #expect(plan.remindedBlock(timer: .idle, skipped: []) == nil)
    #expect(plan.nextReminder(timer: .idle, skipped: []) == nil)
}

@Test func `with no planned block nothing is reminded of or shown as due`() throws {
    let desk = try Desk()
    let plan = try autoPlan(desk, at: monday(11))

    #expect(plan.reminded(timer: .idle, skipped: []).isEmpty)
    #expect(plan.remindedBlock(timer: .idle, skipped: []) == nil)
    #expect(plan.nextReminder(timer: .idle, skipped: []) == nil)
    #expect(plan.reminders(since: monday(9), timer: .idle, skipped: []).isEmpty)
}

// MARK: - With card #187's setting

@Test func `with Ask, and when the block before ends with nothing run before, the reminders come`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 30)
    let plan = try autoPlan(desk, at: monday(11, 10))

    #expect(names(autoRule(.ask).reminders(in: plan, since: monday(11, 5))) == ["Acme"])
    #expect(names(autoRule(.whenBlockEnds).reminders(in: plan, since: monday(11, 5))) == ["Acme"])
    // A run ended by hand starts nothing, so the reminders come too.
    #expect(names(autoRule(.whenBlockEnds, lastRun: endedByHand(monday(10, 50)))
            .reminders(in: plan, since: monday(11, 5))) == ["Acme"])
}

@Test func `at their time a block that starts by itself, or waits for his return, gets no reminder`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 30)
    let plan = try autoPlan(desk, at: monday(11, 10))

    let present = autoRule(.atTheirTime)
    #expect(present.decision(in: plan).isStart)
    #expect(present.reminders(in: plan, since: monday(11, 5)).isEmpty)
    let away = autoRule(.atTheirTime, presence: .away)
    #expect(away.decision(in: plan).waiting != nil)
    #expect(away.reminders(in: plan, since: monday(11, 5)).isEmpty)
    // When the block before ends, one that ran out into it starts, so no reminder either.
    let ran = autoRule(.whenBlockEnds, lastRun: ranOut(monday(11, 2)))
    #expect(ran.decision(in: plan).isStart)
    #expect(ran.reminders(in: plan, since: monday(11, 5)).isEmpty)
}

@Test(arguments: [AutoStart.Setting.ask, .whenBlockEnds, .atTheirTime])
func `a block whose start was undone, or that was due at an end by hand, is not reminded of`(
    setting: AutoStart.Setting,
) throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 30)
    let plan = try autoPlan(desk, at: monday(11, 10))

    #expect(autoRule(setting, skipped: [acme.id]).reminders(in: plan, since: monday(11, 5)).isEmpty)
    #expect(autoRule(setting, skipped: [acme.id]).decision(in: plan) == .none)
    #expect(plan.remindedBlock(timer: .idle, skipped: [acme.id]) == nil)
}

// MARK: - The menu bar's label

/// The label at 11:10 for `state`, with Acme running, nothing tracked since 10:00, and `due` due.
private func dueLabel(_ state: TimerState, due: Workspace?, isDayOff: Bool = false) -> MenuBarLabel {
    let status = TimerStatus(state: state, plannedEnd: nil, blockTimeLeft: 3000, breakTimeLeft: 300)
    return MenuBarLabel(
        status: status, workspace: Workspace(name: "Acme", color: .teal), untrackedSince: monday(10),
        at: monday(11, 10), isDayOff: isDayOff, due: due,
    )
}

@Test func `with nothing running a due block replaces the untracked time with its workspace's name and color`() {
    let globex = Workspace(name: "Globex", color: .indigo)

    #expect(dueLabel(.idle, due: nil) == .idle(untracked: "1:10"))
    #expect(dueLabel(.idle, due: globex) == .due(name: "Globex", color: .indigo))
    // The day off wins.
    #expect(dueLabel(.idle, due: globex, isDayOff: true) == .dayOff)
}

@Test(arguments: [TimerState.working, .paused, .onBreak, .idleBreak])
func `while a block runs, is paused, or a break runs, the label shows that and never the due block`(
    state: TimerState,
) {
    let globex = Workspace(name: "Globex", color: .indigo)

    #expect(dueLabel(state, due: globex) == dueLabel(state, due: nil))
}

@Test func `a due block's long workspace name is cut to 16 characters, the ellipsis included`() {
    let long = Workspace(name: "Globex Corporation Europe", color: .ochre)

    guard case let .due(name, color) = dueLabel(.idle, due: long) else {
        Issue.record("not due")
        return
    }
    #expect(name.count == MenuBarLabel.maximumNameLength)
    #expect(name.hasSuffix("…"))
    #expect(name.hasPrefix("Globex Corpora"))
    #expect(color == .ochre)
}
