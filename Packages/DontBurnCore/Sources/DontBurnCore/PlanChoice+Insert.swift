import Foundation

// Putting a new item inside a planned block, which splits around it, and
// undoing it, as the key I, "Insert here…" and "Insert…" ask.

public extension NewPlanItem {
    /// The new item an insert into the planned `block` at `moment` opens at
    /// `now`, or `nil` for a block with no time left to take one, as a
    /// missed block, see ``PlanChoice/takesInsert(_:now:)``. It starts at
    /// the quarter hour `moment` lies in, as a click does, or, with no
    /// `moment`, as the key I and VoiceOver's "Insert…" ask, at the block's
    /// start. Never before the block's start, and, for a due block, never
    /// before the next quarter hour after `now`, see
    /// ``PlanningDay/Opening/earliestStart``. Its default length is cut at
    /// the block's end, and its form opens on the first other active
    /// workspace in the order of Settings, see
    /// ``PlanningDay/draft(for:lastBreakMinutes:)``. The
    /// timeline and the list both open this one.
    init?(inserting block: TimeBlock, at moment: Date? = nil, now: Date) {
        let time = block.plannedInterval
        guard PlanChoice.takesInsert(.block(block), now: now) else { return nil }
        let earliest = time.start >= now ? time.start : PlanningDay.start(in: DateInterval(start: now, end: time.end))
        let step = TimeInterval(DayPlanner.step * 60)
        // Every time zone in use lies a whole number of quarter hours off UTC,
        // so a quarter hour since 1970 is a quarter hour on the clock.
        let quarter = moment.map {
            Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / step).rounded(.down) * step)
        }
        let start = min(max(quarter ?? earliest, earliest), time.end)
        guard start < time.end else { return nil }
        self.init(start: start, minutes: nil, end: time.end, blockWorkspaceID: block.workspace?.id)
    }
}

public extension PlanChoice {
    /// Chooses the planned `block` when it takes a new item inside it, and
    /// returns the new item an insert into it at `moment` opens at `now`,
    /// see ``NewPlanItem/init(inserting:at:now:)``, or `nil`.
    func insert(into block: TimeBlock, at moment: Date? = nil, now: Date) -> NewPlanItem? {
        guard Self.takesInsert(.block(block), now: now) else { return nil }
        open(.block(block))
        return NewPlanItem(inserting: block, at: moment, now: now)
    }

    /// Whether `item` takes a new item inside it at `now`, see
    /// ``insert(into:at:now:)``: a planned block whose end lies after `now`,
    /// so neither a break nor a missed block. The one rule for the timeline
    /// and the list, see ``DayList/blockTakingInsert(on:now:)``.
    nonisolated static func takesInsert(_ item: PlannedItem, now: Date) -> Bool {
        guard case let .block(block) = item else { return false }
        return block.isPlanned && block.kind == .work && now < block.plannedInterval.end
    }

    /// Adds `draft` on `day` at `now`, splitting what planned blocks lie in
    /// its way, see ``DayPlanner/insert(_:on:now:)``, chooses the new item,
    /// and returns what changed, for an undo.
    @discardableResult
    func add(_ draft: PlanDraft, on day: PlanningDay, planner: DayPlanner, now: Date) throws -> PlanInsertion {
        let insertion = try planner.insert(draft, on: day.plan.day, now: now)
        open(insertion.item)
        return insertion
    }

    /// Undoes `insertion` at `now`, see ``DayPlanner/undo(_:now:)``, and
    /// chooses nothing, as after a removal. A refused undo keeps the choice.
    func undo(_ insertion: PlanInsertion, planner: DayPlanner, now: Date) throws {
        try planner.undo(insertion, now: now)
        clear()
    }
}
