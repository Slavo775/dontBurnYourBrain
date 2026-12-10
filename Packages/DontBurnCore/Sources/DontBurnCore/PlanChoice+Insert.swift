import Foundation

// Putting a new item inside a planned block, which splits around it, and
// undoing it, as the key I, "Insert here…" and "Insert…" ask.

public extension PlanChoice {
    /// Chooses the planned `block` and returns the new item an insert into
    /// it at `moment` opens, or `nil` for a block with no time left to take
    /// one, as a missed block. The item starts at the quarter hour `moment`
    /// lies in, as a click does, or, with no `moment`, as the key I and
    /// VoiceOver's "Insert…" ask, at the block's start. Never before the
    /// block's start, and, for a due block, never before the next quarter
    /// hour after `now`, see ``PlanningDay/Opening/earliestStart``. Its
    /// default length is cut at the block's end, and its form opens on
    /// another workspace than the block's, see ``PlanningDay/draft(for:lastBreakMinutes:)``.
    func insert(into block: TimeBlock, at moment: Date? = nil, now: Date) -> NewPlanItem? {
        let time = block.plannedInterval
        guard Self.takesInsert(.block(block), now: now) else { return nil }
        open(.block(block))
        let earliest = time.start >= now ? time.start : PlanningDay.start(in: DateInterval(start: now, end: time.end))
        let step = TimeInterval(DayPlanner.step * 60)
        // Every time zone in use lies a whole number of quarter hours off UTC,
        // so a quarter hour since 1970 is a quarter hour on the clock.
        let quarter = moment.map {
            Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / step).rounded(.down) * step)
        }
        let start = min(max(quarter ?? earliest, earliest), time.end)
        guard start < time.end else { return nil }
        return NewPlanItem(start: start, minutes: nil, end: time.end, blockWorkspaceID: block.workspace?.id)
    }

    /// Whether `item` takes a new item inside it at `now`, see
    /// ``insert(into:at:now:)``: a planned block whose end lies after `now`,
    /// so neither a break nor a missed block.
    static func takesInsert(_ item: PlannedItem, now: Date) -> Bool {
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
