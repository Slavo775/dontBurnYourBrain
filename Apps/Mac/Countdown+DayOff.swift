import DontBurnCore
import Foundation
import os
import SwiftData

/// Taking a day off by hand and working anyway, as the panel, the
/// right-click menu, the command bar and Today offer it. Each change is
/// saved at once and refreshes the countdown, so the menu bar follows.
/// Also reading today's time off, during the working hours of Settings.
extension Countdown {
    /// Takes today off by hand for `workspace`, or every workspace with
    /// `nil`, and returns whether it was taken.
    @discardableResult
    func takeDayOff(for workspace: Workspace?) -> Bool {
        changeTimeOff("take a day off") { try $0.takeDayOff($1, in: .current, for: workspace) }
    }

    /// Takes back today's day off by hand of `workspace`, or the one of
    /// every workspace with `nil`, and returns whether it was taken back.
    @discardableResult
    func takeBackDayOff(for workspace: Workspace?) -> Bool {
        changeTimeOff("take back a day off") { try $0.takeBackDayOff($1, in: .current, for: workspace) }
    }

    /// Marks worked anyway the time off a start for `workspace` asks about,
    /// once he confirmed the start, see ``DayOff/marksWorkedAnyway(byStarting:)``.
    /// The start follows it, and a time off that could not be marked never holds it up.
    func workAnyway(byStarting workspace: Workspace) {
        markWorkedAnyway(dayOff.marksWorkedAnyway(byStarting: workspace.id))
    }

    /// Marks each of `marks` worked anyway, as Today's "Work anyway" does. It starts nothing.
    func markWorkedAnyway(_ marks: [TimeOffMark]) {
        for mark in marks {
            changeTimeOff("mark time off worked anyway") { planner, _ in try planner.markWorkedAnyway(mark) }
        }
    }

    /// Changes the time off with `change` at this moment, then refreshes.
    /// Returns whether it changed, once the reason it did not is logged.
    @discardableResult
    private func changeTimeOff(_ what: String, _ change: (TimeOffPlanner, Date) throws -> Void) -> Bool {
        guard let context else { return false }
        // First, so the moment is this one, not the last tick's.
        reschedule()
        defer { reschedule() }
        do {
            try change(TimeOffPlanner(context: context), now)
            return true
        } catch {
            // The error alone, never an Out of office entry's title.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "countdown")
                .error("Could not \(what): \(error.localizedDescription)")
            return false
        }
    }
}

extension Countdown {
    /// Today's time off at `now`, read from `context` during the working hours.
    func readDayOff(in context: ModelContext, at now: Date) throws -> DayOff {
        try DayOff(calendars?.today, in: context, now: now, calendar: .current, workingHours: workingHours.hours)
    }

    /// Refreshes each time today's meetings are read again, as after a
    /// change in the calendar or at midnight, and each time the working hours
    /// change, also while frozen, so the day off follows.
    func followChanges() {
        followCalendars()
        followWorkingHours()
    }

    /// Refreshes each time today's meetings are read again, and after each
    /// reading, which may have made room in the plan for meetings.
    private func followCalendars() {
        guard let calendars, context != nil else { return }
        withObservationTracking {
            _ = calendars.today
            _ = calendars.readings
        } onChange: { [weak self] in
            // A bare task, since `onChange` runs once, before the new day is set and on no
            // particular actor: the refresh must read it after, on the main actor, then track again.
            Task { @MainActor in
                self?.reschedule()
                self?.followCalendars()
            }
        }
    }

    /// Refreshes each time the working hours change in Settings, so the day
    /// off follows at once, also with the sample data, which keeps them in memory.
    private func followWorkingHours() {
        withObservationTracking { _ = workingHours.hours } onChange: { [weak self] in
            // As in `followCalendars()`: the refresh must read the new hours, after the change.
            Task { @MainActor in
                self?.reschedule()
                self?.followWorkingHours()
            }
        }
    }
}
