@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #207: a counted meeting that lands on a planned block or break that
// has not started makes room in it, and the time comes back when the meeting
// goes. Read in Prague on Monday 7 December 2026 at 8:00 unless a test says
// otherwise, on the sample workspaces of ``Desk``, with the Acme calendar
// counted in Acme and the Globex calendar in Globex. Every title is invented.

/// A meeting in the Acme calendar from `start` to `end`, whose id, key and
/// title are `key`, accepted with others invited unless said, so it counts.
func roomMeeting(
    _ key: String, _ start: Date, _ end: Date, answer: InvitationAnswer = .accepted,
    availability: EventAvailability = .busy, alone: Bool = false,
) -> CalendarEvent {
    calendarEvent(key, start, end, answer: answer, availability: availability, hasOtherAttendees: !alone)
}

/// "Not going" to the meeting keyed `key`, as the local store keeps it.
func notGoingMark(_ key: String) -> MeetingSkips {
    MeetingSkips([SkippedMeeting(key: key, isSeries: false)])
}

/// `hour:minute` on Prague's clock.
func roomClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute], from: date)
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0)
}

/// A block or break as `workspace start+minutes`, `Break` for a break, then
/// its state unless planned, then `of start+minutes for keys` while it
/// remembers an original, and `kept over keys` once an undo kept it there.
func roomLine(_ block: TimeBlock) -> String {
    let name = block.kind == .break ? "Break" : block.workspace?.name ?? "-"
    var line = "\(name) \(roomClock(block.plannedStart))+\(block.plannedMinutes)"
    if block.stateRaw != TimeBlockState.planned.rawValue {
        line += " \(block.stateRaw)"
    }
    if let start = block.roomOriginalStart, let minutes = block.roomOriginalMinutes {
        line += " of \(roomClock(start))+\(minutes) for \((block.roomMeetingKeys ?? "").replacing("\n", with: ","))"
    }
    if let undone = block.roomUndoneKeys {
        line += " kept over \(undone.replacing("\n", with: ","))"
    }
    return line
}

extension Desk {
    /// Plans a block in `workspace` from `start` for `minutes` on a Monday
    /// with no meetings, read at 8:00.
    @discardableResult
    func plan(_ workspace: Workspace, _ start: Date, _ minutes: Int) throws -> TimeBlock {
        try planner.add(workspace, at: start, minutes: minutes, on: day(), now: morning)
    }

    /// Plans a break named "Lunch" from `start` for `minutes`, as ``plan(_:_:_:)`` plans a block.
    @discardableResult
    func planBreak(_ start: Date, _ minutes: Int) throws -> TimeBlock {
        try planner.addBreak(at: start, minutes: minutes, name: "Lunch", on: day(), now: morning)
    }

    /// The Monday that holds `date` with `events` in the desk's calendars and the "Not going" marks `skips`.
    func roomDay(
        _ events: [CalendarEvent], on date: Date = monday(12), skips: MeetingSkips = MeetingSkips(),
    ) -> MeetingDay {
        MeetingDay(date, in: prague, events: events, choices: calendars, skips: skips)
    }

    /// Makes room for `events` on the day that holds `date`, Monday unless said, at `now`.
    @discardableResult
    func makeRoom(
        _ events: [CalendarEvent], on date: Date = monday(12), skips: MeetingSkips = MeetingSkips(),
        at now: Date = morning,
    ) throws -> RoomAdjustment? {
        try planner.makeRoom(for: [roomDay(events, on: date, skips: skips)], now: now)
    }

    /// Every stored block and break, meeting slots included, by start, as ``roomLine(_:)`` reads them.
    func roomLines() throws -> [String] {
        try context.fetch(FetchDescriptor<TimeBlock>())
            .sorted { ($0.plannedStart, $0.kindRaw) < ($1.plannedStart, $1.kindRaw) }
            .map(roomLine)
    }

    /// The stored block or break whose identifier is `id`, or `nil` once it is gone.
    func record(_ id: UUID) throws -> TimeBlock? {
        try context.fetch(FetchDescriptor<TimeBlock>()).first { $0.id == id }
    }

    /// Monday's planned blocks and breaks at `now`, by start, as ``roomLine(_:)`` reads them.
    func plannedLines(at now: Date = morning) throws -> [String] {
        let plan = try DayPlan(day(), in: context, now: now)
        return (plan.blocks + plan.breaks).sorted { $0.plannedStart < $1.plannedStart }.map(roomLine)
    }
}
