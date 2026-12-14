import Foundation
import SwiftData

/// Making room in the plan for the meetings the calendars hold, after each
/// reading, see ``DayPlanner/makeRoom(for:now:)``.
public extension CalendarConnection {
    /// Reads the meetings of the days from today to the last planned one,
    /// and makes room in the plan for them, see ``makeRoom()``. Nothing
    /// without a clock, the synced store or a listed calendar that counts.
    internal func readPlanDays() async throws {
        planEvents = nil
        guard today != nil, let clock, let synced else { return }
        let interval = try DayPlanner(context: synced).roomInterval(from: clock.now(), in: clock.calendar)
        let counted = Set(groups.flatMap(\.rows).filter(\.isCounted).map(\.id))
        planEvents = try await (interval, reader.events(touching: interval, in: counted))
        try makeRoom()
    }

    /// Makes room in the plan for the meetings of the last reading for the
    /// plan, with the "Not going" marks as they stand, at the clock's
    /// moment, see ``DayPlanner/makeRoom(for:now:)``, and keeps what took
    /// time as ``planAdjustment``, or drops the one it holds once that can
    /// no longer be undone. A plan that is already so changes nothing.
    internal func makeRoom() throws {
        guard today != nil, let clock, let synced, let planEvents else { return }
        let days = try MeetingDay.days(
            in: planEvents.interval, calendar: clock.calendar, events: planEvents.events, choices: choices,
            skips: skips(of: planEvents.events),
        )
        let planner = DayPlanner(context: synced)
        if let adjustment = try planner.makeRoom(for: days, now: clock.now()) {
            planAdjustment = adjustment
        } else if let shown = planAdjustment, try !planner.canUndo(shown) {
            // Its meetings gave the time back, or the plan changed otherwise, so it has nothing left to undo.
            planAdjustment = nil
        }
    }

    /// Puts the plan back as it was before ``planAdjustment`` and drops it,
    /// see ``DayPlanner/undo(_:)``, then makes room again, so whatever else
    /// that reading changed stays so. Throws
    /// ``DayPlanError/insertChanged`` when the plan changed since, and
    /// drops it then too. Nothing without one.
    func undoPlanAdjustment() throws {
        guard let adjustment = planAdjustment, let synced else { return }
        defer { readings += 1 }
        planAdjustment = nil
        try DayPlanner(context: synced).undo(adjustment)
        try makeRoom()
    }
}
