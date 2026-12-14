import Foundation
import SwiftData

public extension DayPlanner {
    /// Plans a break from `start` for `minutes`, named `name`, on `day`, and
    /// returns it: a block of kind break with no workspace, its name as its
    /// note, as ``Swift/String/savedNote`` keeps it. It may be empty.
    ///
    /// Checked as a block is, see ``add(_:at:minutes:project:issue:rhythm:note:on:now:)``.
    /// Throws a ``DayPlanError`` before changing anything.
    @discardableResult
    func addBreak(
        at start: Date, minutes: Int, name: String = "", on day: MeetingDay, now: Date,
    ) throws -> TimeBlock {
        try check(start, minutes: minutes, on: day, now: now, ignoring: nil, isBreak: true)
        let plannedBreak = planBreak(at: start, minutes: minutes, name: name)
        try context.save()
        return plannedBreak
    }

    /// Puts a break planned as ``addBreak(at:minutes:name:on:now:)`` says
    /// into the context and returns it, unsaved.
    internal func planBreak(at start: Date, minutes: Int, name: String) -> TimeBlock {
        let plannedBreak = TimeBlock(.break, plannedStart: start, plannedMinutes: minutes, note: name.savedNote)
        context.insert(plannedBreak)
        return plannedBreak
    }

    /// Changes `plannedBreak` to the start, the length and the name of
    /// `draft`, on `day`, as ``change(_:to:on:now:)`` changes a block: a start
    /// left as it was may have passed. The name becomes its note, as
    /// ``Swift/String/savedNote`` keeps it. The rest of
    /// `draft` is left alone. Throws a ``DayPlanError`` before changing anything.
    func change(_ plannedBreak: TimeBlock, to draft: PlanDraft, on day: MeetingDay, now: Date) throws {
        let plannedBreak = try Self.stored(plannedBreak, in: context)
        try check(
            draft.start, minutes: draft.minutes, on: day, now: now, ignoring: plannedBreak.persistentModelID,
            isBreak: true, keepsStart: draft.start == plannedBreak.plannedStart,
        )
        try forgetRoom(of: plannedBreak)
        plannedBreak.plannedStart = draft.start
        plannedBreak.plannedMinutes = draft.minutes
        plannedBreak.note = draft.name.savedNote
        try context.save()
    }

    /// `item` as `context` holds it, read again from the store, while the
    /// plan may change it: a break, started or not, but not hidden, see ``stored(_:in:)``,
    /// otherwise a block while it is planned, see ``planned(_:in:)``.
    internal static func onPlan(_ item: TimeBlock, in context: ModelContext) throws -> TimeBlock {
        try item.kind == .break ? stored(item, in: context) : planned(item, in: context)
    }

    /// `plannedBreak` as `context` holds it, read again from the store, when
    /// it is a block of kind break there that meetings have not hidden.
    /// Throws ``DayPlanError/breakNotPlanned`` when it was removed or hidden
    /// meanwhile, here or in another context on this store, so a change
    /// through a view that still shows it never reaches the hidden break.
    internal static func stored(_ plannedBreak: TimeBlock, in context: ModelContext) throws -> TimeBlock {
        let id = plannedBreak.id
        let pause = TimeEntryKind.break.rawValue
        let hidden = TimeBlockState.hidden.rawValue
        let found = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate {
            $0.id == id && $0.kindRaw == pause && $0.stateRaw != hidden
        }))
        guard let fresh = found.first else { throw DayPlanError.breakNotPlanned }
        return fresh
    }
}

public extension TimerEngine {
    /// Starts the planned `plannedBreak` at `now`, and returns the break with
    /// nothing running it becomes, of its planned length counted from `now`,
    /// with its note, as ``IdleBreak/init(start:end:note:)`` keeps it.
    ///
    /// Whatever runs ends first, at the same instant, as a planned block's
    /// start ends it. The break is marked done, never running, so it is
    /// offered no more, and stays on the plan. The returned break is the
    /// caller's to keep: it is never stored as time. Read again from the
    /// store first, so one removed or started meanwhile, here or in another
    /// context on this store, is refused with ``DayPlanError/breakNotPlanned``,
    /// and one of zero minutes or less, or longer than
    /// ``IdleBreak/maximumLength``, with ``TimerEngineError/invalidMinutes``,
    /// both before anything changes.
    func start(plannedBreak: TimeBlock, at now: Date) throws -> IdleBreak {
        let plannedBreak = try DayPlanner.stored(plannedBreak, in: context)
        guard !plannedBreak.isStarted else { throw DayPlanError.breakNotPlanned }
        let end = now.addingTimeInterval(TimeInterval(plannedBreak.plannedMinutes) * 60)
        guard plannedBreak.plannedMinutes > 0,
              let started = IdleBreak(start: now, end: end, note: plannedBreak.note)
        else { throw TimerEngineError.invalidMinutes }
        try settle(at: now)
        _ = try endRunning(at: now)
        plannedBreak.state = .done
        try context.save()
        return started
    }
}
