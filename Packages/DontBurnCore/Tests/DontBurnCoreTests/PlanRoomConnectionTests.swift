@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

// Card #207: the calendar connection makes room after each reading and each
// "Not going" mark, keeps the line, and undoes it, read at 8:00 on Monday in
// Prague with the Acme calendar counted in Acme, see ``PlanRoomFixture``.
// When the calendars cannot be read, or no plan is there, nothing changes.

/// Why a stand-in reading of events failed.
private struct EventsFailed: Error {}

/// The sample calendars with no event but those a test saves, whose reading
/// of events number `failing` and every later one throws.
private final class FailingEvents: CalendarReading {
    let sample = SampleCalendar(calendars: SampleData.calendars)
    private let failing: Int
    private let readings = Mutex(0)

    init(failingReading failing: Int) {
        self.failing = failing
    }

    func calendars() async throws -> [EventCalendar] {
        try await sample.calendars()
    }

    func events(touching interval: DateInterval, in calendarIDs: Set<String>) async throws -> [CalendarEvent] {
        let reading = readings.withLock { count in
            count += 1
            return count
        }
        guard reading < failing else { throw EventsFailed() }
        return try await sample.events(touching: interval, in: calendarIDs)
    }

    func changes() -> AsyncStream<Void> {
        sample.changes()
    }
}

/// A desk whose plan the connection to `reader`'s calendars makes room in.
@MainActor
private struct RoomCalendars {
    let desk: Desk
    let sample: SampleCalendar
    let calendars: CalendarConnection

    /// The Acme calendar counted unless `counted` is false, read while `access` allows.
    init(access: CalendarAccess = .allowed, counted: Bool = true, failingReading: Int? = nil) throws {
        desk = try Desk()
        let kept = try localCalendarContext()
        kept.insert(CalendarChoice(calendarID: acmeTeam, isCounted: counted, workspaceID: desk.acme.id))
        try kept.save()
        let reader: any CalendarReading
        if let failingReading {
            let failing = FailingEvents(failingReading: failingReading)
            sample = failing.sample
            reader = failing
        } else {
            sample = SampleCalendar(calendars: SampleData.calendars)
            reader = sample
        }
        calendars = CalendarConnection(
            permission: StandInCalendarPermission(access), reader: reader, context: kept,
            today: (prague, { morning }), synced: desk.context,
        )
    }

    /// The meetings of the line, as `start–end`.
    var line: [String] {
        (calendars.planAdjustment?.meetings ?? []).map { "\(roomClock($0.start))–\(roomClock($0.end))" }
    }
}

/// The meeting that makes room in the Acme block from 10:00 to 12:00.
private let sync = roomMeeting("Acme sync", monday(10, 30), monday(11))

// MARK: - Readings

@MainActor
@Test func `a reading makes room for a meeting added to a calendar, and gives it back once it is gone`() async throws {
    let room = try RoomCalendars()
    try room.desk.plan(room.desk.acme, monday(10), 120)
    try await room.calendars.reload()
    #expect(room.calendars.planAdjustment == nil)

    room.sample.save(sync)
    try await room.calendars.reload()

    #expect(try room.desk.roomLines() == [
        "Acme 10:00+30 of 10:00+120 for Acme sync", "Acme 11:00+60 of 10:00+120 for Acme sync",
    ])
    #expect(room.line == ["10:30–11:00"])

    room.desk.personal.name = "Personal side"
    try await room.calendars.reload()
    #expect(room.desk.context.hasChanges)
    #expect(room.line == ["10:30–11:00"])

    room.sample.remove(sync.id)
    try await room.calendars.reload()

    #expect(try room.desk.roomLines() == ["Acme 10:00+120"])
    #expect(room.calendars.planAdjustment == nil)
}

@MainActor
@Test func `"Not going" gives the plan back at once, and "Going after all" makes room again`() async throws {
    let room = try RoomCalendars()
    try room.desk.plan(room.desk.acme, monday(10), 120)
    room.sample.save(sync)
    try await room.calendars.reload()

    try room.calendars.mark(.notGoing, sync)

    #expect(try room.desk.roomLines() == ["Acme 10:00+120"])
    #expect(room.calendars.planAdjustment == nil)

    try room.calendars.mark(.goingAfterAll, sync)

    #expect(try room.desk.roomLines().count == 2)
    #expect(room.line == ["10:30–11:00"])
}

@MainActor
@Test func `a newer adjustment replaces the line, and a later planned day makes room too`() async throws {
    let room = try RoomCalendars()
    try room.desk.plan(room.desk.acme, monday(10), 120)
    try room.desk.planner.add(
        room.desk.globex, at: tuesday(14), minutes: 60, on: room.desk.day(on: tuesday(12)), now: morning,
    )
    room.sample.save(sync)
    try await room.calendars.reload()

    room.sample.save(roomMeeting("Acme review", tuesday(14, 30), tuesday(15)))
    try await room.calendars.reload()

    #expect(room.line == ["14:30–15:00"])
    #expect(try room.desk.roomLines() == [
        "Acme 10:00+30 of 10:00+120 for Acme sync", "Acme 11:00+60 of 10:00+120 for Acme sync",
        "Globex 14:00+30 of 14:00+60 for Acme review",
    ])
}

// MARK: - Undo

@MainActor
@Test func `undo puts the plan back, counts as a reading, and later readings leave it over the meeting`() async throws {
    let room = try RoomCalendars()
    try room.desk.plan(room.desk.acme, monday(10), 120)
    room.sample.save(sync)
    try await room.calendars.reload()
    // The first reading finds the plan already under the meeting, as at the first start after an update.
    #expect(try room.desk.roomLines().count == 2)
    #expect(room.line == ["10:30–11:00"])
    let readings = room.calendars.readings

    try room.calendars.undoPlanAdjustment()

    #expect(room.calendars.readings == readings + 1)
    #expect(room.calendars.planAdjustment == nil)
    #expect(try room.desk.roomLines() == ["Acme 10:00+120 kept over Acme sync"])

    try await room.calendars.reload()

    #expect(room.calendars.planAdjustment == nil)
    #expect(try room.desk.roomLines() == ["Acme 10:00+120 kept over Acme sync"])
}

@MainActor
@Test func `undo after a change by hand is refused, changes nothing, and drops the line`() async throws {
    let room = try RoomCalendars()
    try room.desk.plan(room.desk.acme, monday(10), 120)
    room.sample.save(sync)
    try await room.calendars.reload()
    let copy = try #require(try room.desk.dayPlan(room.desk.day(), at: morning).blocks.last)
    try room.desk.planner.changeLength(of: copy, to: 45, on: room.desk.roomDay([sync]), now: morning)

    #expect(throws: DayPlanError.insertChanged) {
        try room.calendars.undoPlanAdjustment()
    }

    #expect(try room.desk.roomLines() == ["Acme 10:00+30", "Acme 11:00+45"])
    #expect(room.calendars.planAdjustment == nil)
}

// MARK: - Without the part

/// How the connection cannot make room.
enum RoomMissing: CaseIterable, Sendable {
    case notAsked
    case refused
    case notCounted
    case failedReading
    case failedPlanReading
}

@MainActor
@Test(arguments: RoomMissing.allCases)
func `without calendars to read, nothing runs, nothing changes and no line shows`(missing: RoomMissing) async throws {
    let room = switch missing {
    case .notAsked: try RoomCalendars(access: .notAsked)
    case .refused: try RoomCalendars(access: .refused)
    case .notCounted: try RoomCalendars(counted: false)
    case .failedReading: try RoomCalendars(failingReading: 1)
    case .failedPlanReading: try RoomCalendars(failingReading: 2)
    }
    try room.desk.plan(room.desk.acme, monday(10), 120)
    room.sample.save(sync)

    _ = try? await room.calendars.reload()

    #expect(try room.desk.roomLines() == ["Acme 10:00+120"])
    #expect(room.calendars.planAdjustment == nil)
    try room.calendars.reskip()
    #expect(try room.desk.roomLines() == ["Acme 10:00+120"])
}

@MainActor
@Test func `with no plan, a reading changes nothing and shows no line`() async throws {
    let room = try RoomCalendars()
    room.sample.save(sync)

    try await room.calendars.reload()

    #expect(room.calendars.today?.meetings == [sync])
    #expect(room.calendars.planAdjustment == nil)
    #expect(try room.desk.roomLines().isEmpty)
}
