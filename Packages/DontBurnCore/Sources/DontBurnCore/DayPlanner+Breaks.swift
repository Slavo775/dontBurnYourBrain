import Foundation
import SwiftData

public extension DayPlanner {
    /// Plans a break from `start` for `minutes`, named `name`, on `day`, and
    /// returns it. The name is trimmed, and may be empty.
    ///
    /// Checked as a block is, see ``add(_:at:minutes:project:issue:rhythm:on:now:)``.
    /// Throws a ``DayPlanError`` before changing anything.
    @discardableResult
    func addBreak(
        at start: Date, minutes: Int, name: String = "", on day: MeetingDay, now: Date,
    ) throws -> PlannedBreak {
        try check(start, minutes: minutes, on: day, now: now, ignoring: nil)
        let plannedBreak = PlannedBreak(plannedStart: start, plannedMinutes: minutes, name: name.trimmed)
        context.insert(plannedBreak)
        try context.save()
        return plannedBreak
    }

    /// Moves `plannedBreak` to start at `start`, on `day`, keeping its length,
    /// as ``move(_:to:on:now:)`` moves a block.
    func move(_ plannedBreak: PlannedBreak, to start: Date, on day: MeetingDay, now: Date) throws {
        let plannedBreak = try Self.stored(plannedBreak, in: context)
        try check(
            start, minutes: plannedBreak.plannedMinutes, on: day, now: now, ignoring: plannedBreak.persistentModelID,
        )
        plannedBreak.plannedStart = start
        try context.save()
    }

    /// Changes `plannedBreak`'s length to `minutes`, keeping its start, on
    /// `day`, as ``changeLength(of:to:on:now:)`` changes a block's.
    func changeLength(of plannedBreak: PlannedBreak, to minutes: Int, on day: MeetingDay, now: Date) throws {
        let plannedBreak = try Self.stored(plannedBreak, in: context)
        try check(
            plannedBreak.plannedStart, minutes: minutes, on: day, now: now,
            ignoring: plannedBreak.persistentModelID, keepsStart: true,
        )
        plannedBreak.plannedMinutes = minutes
        try context.save()
    }

    /// Changes `plannedBreak` to the start, the length and the name of
    /// `draft`, on `day`, as ``change(_:to:on:now:)`` changes a block: a start
    /// left as it was may have passed. The rest of `draft` is left alone.
    /// Throws a ``DayPlanError`` before changing anything.
    func change(_ plannedBreak: PlannedBreak, to draft: PlanDraft, on day: MeetingDay, now: Date) throws {
        let plannedBreak = try Self.stored(plannedBreak, in: context)
        try check(
            draft.start, minutes: draft.minutes, on: day, now: now, ignoring: plannedBreak.persistentModelID,
            keepsStart: draft.start == plannedBreak.plannedStart,
        )
        plannedBreak.plannedStart = draft.start
        plannedBreak.plannedMinutes = draft.minutes
        plannedBreak.name = draft.name.trimmed
        try context.save()
    }

    /// Removes `plannedBreak` from the store, wherever it lies. A break with
    /// nothing running that it started goes on. Throws
    /// ``DayPlanError/breakNotPlanned`` for one already removed.
    func remove(_ plannedBreak: PlannedBreak) throws {
        try context.delete(Self.stored(plannedBreak, in: context))
        try context.save()
    }

    /// `plannedBreak` as `context` holds it, read again from the store.
    /// Throws ``DayPlanError/breakNotPlanned`` when it was removed meanwhile, here
    /// or in another context on this store.
    internal static func stored(_ plannedBreak: PlannedBreak, in context: ModelContext) throws -> PlannedBreak {
        let id = plannedBreak.id
        guard let fresh = try context.fetch(FetchDescriptor<PlannedBreak>(predicate: #Predicate { $0.id == id })).first
        else { throw DayPlanError.breakNotPlanned }
        return fresh
    }
}

public extension TimerEngine {
    /// Starts the planned `plannedBreak` at `now`, and returns the break with
    /// nothing running it becomes, of its planned length counted from `now`.
    ///
    /// Whatever runs ends first, at the same instant, as a planned block's
    /// start ends it. The break is marked started, so it is offered no more,
    /// and stays on the plan. The returned break is the caller's to keep: it
    /// is never stored as time. Read again from the store first, so one
    /// removed or started meanwhile, here or in another context on this
    /// store, is refused with ``DayPlanError/breakNotPlanned``, and one of zero
    /// minutes or less, or longer than ``IdleBreak/maximumLength``, with
    /// ``TimerEngineError/invalidMinutes``, both before anything changes.
    func start(planned plannedBreak: PlannedBreak, at now: Date) throws -> IdleBreak {
        let plannedBreak = try DayPlanner.stored(plannedBreak, in: context)
        guard !plannedBreak.isStarted else { throw DayPlanError.breakNotPlanned }
        let end = now.addingTimeInterval(TimeInterval(plannedBreak.plannedMinutes) * 60)
        guard plannedBreak.plannedMinutes > 0, let started = IdleBreak(start: now, end: end) else {
            throw TimerEngineError.invalidMinutes
        }
        try settle(at: now)
        _ = try endRunning(at: now)
        plannedBreak.startedAt = now
        try context.save()
        return started
    }
}

private extension String {
    /// The text without the white space at either end.
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
