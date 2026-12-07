@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

// Card #128: a reading that fails while the connection follows the calendars
// is handed on, and following goes on to the next change.

/// Why a stand-in listing failed.
private struct ListingFailed: Error {}

/// The sample calendars, whose listing number `failing` throws, and whose
/// changes the test sends one by one with ``change()``.
private final class FailingCalendarReader: CalendarReading {
    /// The sample calendars it reads, whose events a test can move.
    let sample = SampleData.calendarReader(in: prague)
    private let failing: Int
    private let listings = Mutex(0)
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init(failingListing failing: Int) {
        self.failing = failing
        (stream, continuation) = AsyncStream<Void>.makeStream()
    }

    func calendars() async throws -> [EventCalendar] {
        let listing = listings.withLock { count in
            count += 1
            return count
        }
        if listing == failing {
            throw ListingFailed()
        }
        return try await sample.calendars()
    }

    func events(touching interval: DateInterval, in calendarIDs: Set<String>) async throws -> [CalendarEvent] {
        try await sample.events(touching: interval, in: calendarIDs)
    }

    func changes() -> AsyncStream<Void> {
        stream
    }

    /// Tells the connection that the calendars changed.
    func change() {
        continuation.yield()
    }
}

/// How many failed readings were handed on.
@MainActor
private final class FailureCount {
    var value = 0
}

/// A connection to `reader`, with both sample calendars counted, read at 9:10
/// on Monday in Prague, whose permission tells `hearing` each time it is read.
@MainActor
private func followedConnection(
    _ reader: FailingCalendarReader, hearing: AsyncStream<CalendarStep>.Continuation,
) throws -> CalendarConnection {
    let context = try localCalendarContext()
    context.insert(CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace))
    context.insert(CalendarChoice(calendarID: globexProjects, isCounted: true, workspaceID: globexWorkspace))
    try context.save()
    return CalendarConnection(
        permission: FakeCalendarPermission(.allowed, reads: hearing), reader: reader, context: context,
        today: (prague, { monday(9, 10) }),
    )
}

/// Follows `calendars` on a task of its own, counting each failed reading
/// in `failures` and telling `hearing`, which also hears when following ends.
@MainActor
private func follow(
    _ calendars: CalendarConnection, failures: FailureCount, hearing: AsyncStream<CalendarStep>.Continuation,
) -> Task<Void, Never> {
    Task {
        do {
            try await calendars.follow { _ in
                failures.value += 1
                hearing.yield(.failed)
            }
        } catch {
            Issue.record(error)
        }
        hearing.yield(.ended)
    }
}

/// The start of Acme weekly in `calendars`' today, or `nil` without it.
@MainActor
private func weeklyStart(_ calendars: CalendarConnection) -> Date? {
    calendars.today?.meetings.first { $0.title == "Acme weekly" }?.start
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a reading that fails at a change is handed on once, and the next change's meetings still arrive`() async throws {
    let (heard, hearing) = AsyncStream<CalendarStep>.makeStream()
    var steps = heard.makeAsyncIterator()
    let reader = FailingCalendarReader(failingListing: 2)
    let calendars = try followedConnection(reader, hearing: hearing)
    let failures = FailureCount()
    #expect(await steps.next() == .permissionRead)

    let following = follow(calendars, failures: failures, hearing: hearing)
    // Each wait ends on the step itself, or with nil when the time limit cancels the test.
    #expect(await steps.next() == .permissionRead)
    reader.change()
    #expect(await steps.next() == .permissionRead)
    #expect(await steps.next() == .failed)
    // The failed reading kept what the first one read.
    #expect(weeklyStart(calendars) == monday(9, 30))

    let weekly = try #require(calendars.today?.meetings.first { $0.title == "Acme weekly" })
    reader.sample.save(CalendarEvent(
        id: weekly.id, calendarID: weekly.calendarID, title: weekly.title, start: monday(14), end: monday(14, 30),
    ))
    reader.change()
    #expect(await steps.next() == .permissionRead)
    following.cancel()
    #expect(await steps.next() == .ended)

    #expect(failures.value == 1)
    #expect(weeklyStart(calendars) == monday(14))
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a first reading that fails is handed on once, and following goes on to the next change`() async throws {
    let (heard, hearing) = AsyncStream<CalendarStep>.makeStream()
    var steps = heard.makeAsyncIterator()
    let reader = FailingCalendarReader(failingListing: 1)
    let calendars = try followedConnection(reader, hearing: hearing)
    let failures = FailureCount()
    #expect(await steps.next() == .permissionRead)

    let following = follow(calendars, failures: failures, hearing: hearing)
    #expect(await steps.next() == .permissionRead)
    #expect(await steps.next() == .failed)
    #expect(calendars.today == nil)
    #expect(calendars.groups.isEmpty)

    reader.change()
    #expect(await steps.next() == .permissionRead)
    following.cancel()
    #expect(await steps.next() == .ended)

    #expect(failures.value == 1)
    #expect(calendars.groups.count == 2)
    #expect(calendars.today?.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])
}
