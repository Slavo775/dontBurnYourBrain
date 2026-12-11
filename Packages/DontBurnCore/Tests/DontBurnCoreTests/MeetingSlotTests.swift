@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #176: a meeting slot counts a meeting that has not started toward a
// workspace's plan, by the meeting's key, at the meeting's current times. On
// Monday 7 December 2026 in Prague, counted at 8:00, with Acme weekly from 10
// to 11 in the Acme calendar and Globex sync from 14 to 14:30 in Globex's.

private let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
private let sync = calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects)

/// Every meeting slot in the store, as `workspace start+minutes key`.
private func slotLines(_ context: ModelContext) throws -> [String] {
    let kind = TimeEntryKind.meeting.rawValue
    return try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.kindRaw == kind }))
        .map { "\(blockLine($0)) \($0.calendarEventKey ?? "-")" }
        .sorted()
}

/// A slot stored as another Mac would sync it in: counting `meeting` in
/// `workspace`, with the identifier `id`.
private func syncedSlot(_ meeting: CalendarEvent, in workspace: Workspace, id: String, _ desk: Desk) throws {
    let slot = TimeBlock(.meeting, plannedStart: meeting.start, plannedMinutes: 60, note: "")
    slot.id = try #require(UUID(uuidString: id))
    desk.context.insert(slot)
    slot.workspace = workspace
    slot.calendarEventKey = meeting.key
    try desk.context.save()
}

/// The summary of `events` on Monday, from 9:00 to 17:00, at 8:00.
private func summary(_ events: [CalendarEvent], _ desk: Desk) throws -> DayPlan.Summary {
    let day = desk.day(events)
    return try desk.dayPlan(day, at: morning).summary(of: nineToFive.interval(on: day, in: prague))
}

/// Each workspace row of `summary` as `workspace planned`, in minutes.
private func plannedLines(_ summary: DayPlan.Summary) -> [String] {
    summary.workspaces.map { "\($0.workspace.name) \(Int($0.planned / 60))" }
}

@Test func `a count makes one slot with the meeting's key, never a block, and a second count adds none`() throws {
    let desk = try Desk()

    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    // The same meeting counted again, as from the panel after the timeline.
    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    try desk.engine.count(weekly, for: desk.globex.id, at: morning)

    #expect(try slotLines(desk.context) == ["Acme 10:00+60 \(weekly.key)"])
    let slot = try #require(try desk.context.fetch(FetchDescriptor<TimeBlock>()).first)
    #expect(slot.kind == .meeting)
    #expect(slot.state == .planned)
    let plan = try desk.dayPlan(desk.day([weekly, sync]), at: morning)
    #expect(plan.blocks.isEmpty)
    #expect(plan.breaks.isEmpty)
    #expect(plan.meetingSlots.workspace(for: weekly) == desk.acme)
    #expect(plan.meetingSlots.workspace(for: sync) == nil)
}

@Test func `a count is refused once the meeting started, once it was added, and for a workspace that is gone`() throws {
    let desk = try Desk()

    #expect(throws: MeetingEntryError.started) {
        try desk.engine.count(weekly, for: desk.acme.id, at: monday(10))
    }
    #expect(throws: MeetingEntryError.started) {
        try desk.engine.count(weekly, for: desk.acme.id, at: monday(10, 30))
    }
    #expect(throws: MeetingEntryError.noWorkspace) {
        try desk.engine.count(weekly, for: UUID(), at: morning)
    }
    // Added on another Mac, whose entries arrived before this clock reached the meeting.
    try desk.engine.take(weekly, in: desk.acme.id, at: monday(12))
    #expect(throws: MeetingEntryError.taken) {
        try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    }
    #expect(try slotLines(desk.context).isEmpty)
}

@Test func `a counted meeting is in its workspace's planned row, not the meetings row, and counts once`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 60)
    // Overlapping the weekly, as sync or a meeting moved later can leave a block.
    try desk.stored(desk.acme, monday(10, 30), 60)

    let before = try summary([weekly, sync], desk)
    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    let after = try summary([weekly, sync], desk)

    // The weekly and the sync, then the sync alone.
    #expect(before.meetings == mins(60 + 30))
    #expect(after.meetings == mins(30))
    // 9:00–10:00 and 10:30–11:30, then 9:00 to 11:30 once, the weekly between them.
    #expect(plannedLines(before) == ["Acme 120"])
    #expect(plannedLines(after) == ["Acme 150"])
    // 9:00 to 11:30 and 14:00 to 14:30 either way.
    #expect(before.planned == mins(180))
    #expect(after.planned == mins(180))
}

@Test func `a meeting counted for another workspace leaves the meetings row for that workspace's row`() throws {
    let desk = try Desk()

    try desk.engine.count(weekly, for: desk.globex.id, at: morning)
    let counted = try summary([weekly, sync], desk)

    #expect(counted.meetings == mins(30))
    #expect(plannedLines(counted) == ["Globex 60"])
    #expect(counted.planned == mins(90))
}

@Test func `the slot follows its meeting by key when the meeting moves`() throws {
    let desk = try Desk()
    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    let moved = CalendarEvent(
        id: "Acme weekly, moved", key: weekly.key, calendarID: acmeTeam, title: "Acme weekly",
        start: monday(15), end: monday(16, 30),
    )

    let plan = try desk.dayPlan(desk.day([moved, sync]), at: morning)
    let counted = try summary([moved, sync], desk)

    #expect(plan.meetingSlots.workspace(for: moved) == desk.acme)
    // The meeting's new hour and a half, not the hour it had when it was counted.
    #expect(plannedLines(counted) == ["Acme 90"])
    #expect(counted.meetings == mins(30))
    #expect(try slotLines(desk.context) == ["Acme 10:00+60 \(weekly.key)"])
}

@Test func `a removed meeting, or a calendar that stops counting, counts nothing, and the slot stays stored`() throws {
    let desk = try Desk()
    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    let notCounting = counting((globexProjects, desk.globex.id))

    let removed = try summary([sync], desk)
    let stopped = try desk.dayPlan(desk.day([weekly, sync], choices: notCounting), at: morning)

    #expect(plannedLines(removed).isEmpty)
    #expect(removed.planned == mins(30))
    #expect(stopped.meetingSlots.workspace(for: weekly) == nil)
    #expect(try stopped.summary(of: mondayWorkingDay).workspaces.isEmpty)
    #expect(try slotLines(desk.context) == ["Acme 10:00+60 \(weekly.key)"])
    // Once the meeting is back, the stored slot counts it in its row again.
    #expect(try plannedLines(summary([weekly, sync], desk)) == ["Acme 60"])
}

@Test(arguments: [false, true])
func `duplicate slots from two Macs count once, in the workspace of the slot whose identifier sorts first`(
    firstSortsLast: Bool,
) throws {
    let desk = try Desk()
    let first = ("00000000-0000-0000-0000-000000000001", desk.globex)
    let last = ("FFFFFFFF-0000-0000-0000-000000000001", desk.acme)

    for (id, workspace) in firstSortsLast ? [last, first] : [first, last] {
        try syncedSlot(weekly, in: workspace, id: id, desk)
    }

    let plan = try desk.dayPlan(desk.day([weekly, sync]), at: morning)
    #expect(plan.meetingSlots.workspace(for: weekly) == desk.globex)
    let counted = try summary([weekly, sync], desk)
    #expect(plannedLines(counted) == ["Globex 60"])
    #expect(counted.meetings == mins(30))
    let offers = try desk.meetingOffers([weekly, sync], at: morning)
    #expect(try #require(offers.offer(for: weekly)).countedFor == desk.globex)
    #expect(try desk.engine.trackedTime(of: weekly, in: prague)?.workspace == desk.globex)
    // A count on this Mac adds no third one.
    try desk.engine.count(weekly, for: desk.acme.id, at: morning)
    #expect(try slotLines(desk.context).count == 2)
}
