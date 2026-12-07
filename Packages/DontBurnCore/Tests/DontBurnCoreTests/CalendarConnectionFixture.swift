@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization

// Card #127: stand-ins for the permission and the calendars, so no test
// touches EventKit or asks macOS for anything.

/// What a test hears from work on another task.
enum CalendarStep: Equatable {
    /// The connection read the permission.
    case permissionRead
    /// A stream of changes yielded.
    case change
    /// A reading failed and was handed on.
    case failed
    /// The work ended.
    case ended
}

/// A permission the test sets, which counts each request and answers one
/// made from "not asked" with `answer`, as the owner would in the prompt.
final class FakeCalendarPermission: CalendarPermission {
    private struct State {
        var access: CalendarAccess
        var requests = 0
    }

    private let state: Mutex<State>
    private let answer: CalendarAccess
    private let reads: AsyncStream<CalendarStep>.Continuation?

    init(
        _ access: CalendarAccess, answer: CalendarAccess = .allowed,
        reads: AsyncStream<CalendarStep>.Continuation? = nil,
    ) {
        state = Mutex(State(access: access))
        self.answer = answer
        self.reads = reads
    }

    /// How often the permission was asked for.
    var requests: Int {
        state.withLock { $0.requests }
    }

    /// Changes the permission, as the owner does in System Settings.
    func set(_ access: CalendarAccess) {
        state.withLock { $0.access = access }
    }

    func access() -> CalendarAccess {
        let access = state.withLock { $0.access }
        reads?.yield(.permissionRead)
        return access
    }

    func requestAccess() async -> CalendarAccess {
        state.withLock { state in
            state.requests += 1
            if state.access == .notAsked {
                state.access = answer
            }
            return state.access
        }
    }
}

/// The sample calendars, whose stream of changes yields `changes` times at
/// once and ends, so following it returns. Counts each listing and fetch,
/// and keeps the calendars each reading of events asked for. Lists no event.
final class CountingCalendarReader: CalendarReading {
    private let counts = Mutex((listings: 0, refetches: 0, eventReadings: [Set<String>]()))
    private let changeCount: Int

    init(changes: Int = 0) {
        changeCount = changes
    }

    var listings: Int {
        counts.withLock { $0.listings }
    }

    var refetches: Int {
        counts.withLock { $0.refetches }
    }

    /// The calendars each reading of events asked for, in order.
    var eventReadings: [Set<String>] {
        counts.withLock { $0.eventReadings }
    }

    func calendars() async throws -> [EventCalendar] {
        counts.withLock { $0.listings += 1 }
        return SampleData.calendars
    }

    func events(touching _: DateInterval, in calendarIDs: Set<String>) async throws -> [CalendarEvent] {
        counts.withLock { $0.eventReadings.append(calendarIDs) }
        return []
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        for _ in 0 ..< changeCount {
            continuation.yield()
        }
        continuation.finish()
        return stream
    }

    func refetch() async {
        counts.withLock { $0.refetches += 1 }
    }
}

/// The sample calendar Acme team, in the account Acme.
let sampleAcmeCalendar = SampleData.calendars[0]

/// The sample calendar Globex projects, in the account Globex.
let sampleGlobexCalendar = SampleData.calendars[1]

/// A context of a new local store kept in memory.
func localCalendarContext() throws -> ModelContext {
    try ModelContext(ModelStore.localInMemory())
}

/// A connection to the sample calendars while the permission is allowed,
/// with the choices kept in `context`.
@MainActor
func allowedConnection(_ context: ModelContext) -> CalendarConnection {
    CalendarConnection(permission: FakeCalendarPermission(.allowed), reader: CountingCalendarReader(), context: context)
}

/// A calendar `id`, named `title`, in `account`, with no color.
func namedCalendar(_ id: String, _ title: String, in account: String) -> EventCalendar {
    EventCalendar(id: id, title: title, account: account)
}

/// Every row of `groups`, in the order they are listed.
func listedRows(_ groups: [CalendarGroup]) -> [CalendarRow] {
    groups.flatMap(\.rows)
}
