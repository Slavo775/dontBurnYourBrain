import DontBurnCore
import Foundation
import Observation
import SwiftData
import Synchronization
import Testing

// Card #206: Dismiss on a meeting in Proposed keeps it out of the group in
// `AgentTime.json`, at once, whatever the proposals switch says and with no
// hook event, also after a restart, until the window drops it. The store is
// in memory, the file lives in a temporary folder, and the defaults are a
// suite of their own, removed afterwards. Every title is invented.

/// Gregorian in UTC, so the day of each instant does not hang on the Mac's time zone.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// Monday 12 January 2026 at 9:41:30 UTC, the moment Proposed is read at.
private let now = Date(timeIntervalSince1970: 1_768_210_890)

/// Midnight of Sunday 11 January 2026, UTC, the day the meeting lies on.
private let sunday = utc.startOfDay(for: now.addingTimeInterval(-24 * 3600))

/// An in-memory store with Acme, whose calendar holds Sunday's Acme weekly, over and not added.
@MainActor
private struct WaitingMeetingDesk {
    let container: ModelContainer
    let days: [MeetingDay]

    init() throws {
        container = try ModelStore.inMemory()
        let acme = Workspace(name: "Acme", color: .teal)
        container.mainContext.insert(acme)
        try container.mainContext.save()
        let choices = CalendarChoices([CalendarChoice(calendarID: "acme-team", isCounted: true, workspaceID: acme.id)])
        let weekly = CalendarEvent(
            id: "acme-weekly", calendarID: "acme-team", title: "Acme weekly",
            start: sunday.addingTimeInterval(9.5 * 3600), end: sunday.addingTimeInterval(10 * 3600),
        )
        days = [MeetingDay(sunday, in: utc, events: [weekly], choices: choices)]
    }

    /// The meetings waiting in Proposed with `log`'s dismissals.
    func waiting(_ log: AgentTimeLog) throws -> [ProposedMeetings.Meeting] {
        try ProposedMeetings(
            days, choices: days[0].choices, log: log, in: container.mainContext, now: now, calendar: utc,
            keepsTime: { _ in true },
        ).meetings
    }
}

@MainActor
struct MeetingDismissMonitorTests {
    private let name = "MeetingDismissMonitorTests.\(UUID().uuidString)"

    @Test func `a dismissed meeting is saved with proposals off and no hook event, and stays after a restart`(
    ) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "DontBurnTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A folder of this test's own, so a failure to remove it only leaves it for the system to clear.
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let desk = try WaitingMeetingDesk()
        let monitor = SessionMonitor(directory: folder, receiver: FakeChannel(), defaults: defaults, now: now)
        monitor.proposals.isOn = false
        let weekly = try #require(try desk.waiting(monitor.agentTime).first)

        monitor.dismiss(weekly)

        #expect(monitor.agentTime.dismissedMeetings == ["acme-weekly": sunday])
        #expect(AgentTimeLog.load(in: folder).dismissedMeetings == ["acme-weekly": sunday])
        #expect(try desk.waiting(monitor.agentTime).isEmpty)

        let restarted = SessionMonitor(directory: folder, receiver: FakeChannel(), defaults: defaults, now: now)
        #expect(try desk.waiting(restarted.agentTime).isEmpty)

        let fifteenDays = TimeInterval((AgentTimeLog.keepingDays + 1) * 24 * 3600)
        let later = SessionMonitor(
            directory: folder, receiver: FakeChannel(), defaults: defaults, now: sunday.addingTimeInterval(fifteenDays),
        )
        #expect(later.agentTime.dismissedMeetings.isEmpty)
        #expect(AgentTimeLog.load(in: folder).dismissedMeetings.isEmpty)
    }

    @Test func `with the sample sessions a dismissal is kept in memory, and the window reads it at once`() throws {
        let desk = try WaitingMeetingDesk()
        let monitor = SessionMonitor(sample: SessionStore())
        let weekly = try #require(try desk.waiting(monitor.agentTime).first)
        let changes = Mutex(0)
        withObservationTracking { _ = monitor.agentTime } onChange: { changes.withLock { $0 += 1 } }

        monitor.dismiss(weekly)

        #expect(changes.withLock { $0 } == 1)
        #expect(monitor.agentTime.dismissedMeetings == ["acme-weekly": sunday])
        #expect(try desk.waiting(monitor.agentTime).isEmpty)
    }
}
