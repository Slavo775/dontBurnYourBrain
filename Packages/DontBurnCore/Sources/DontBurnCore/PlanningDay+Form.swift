import Foundation

// What the plan's form and Today's notes ask of the day: a new item's length
// once its kind is chosen, which hours a block lies outside of, and whether
// its workspace is off.

/// The hours a planned block lies outside of, which its note names, on the
/// plan's day.
public enum OutsideHours: Equatable, Sendable {
    /// Outside the workspace's own hours: "Outside Acme's hours (7:00 to 9:00)".
    case ownHours(name: String, DateInterval)
    /// Outside the day's hours from Settings, General, for a workspace
    /// without its own: "Outside your working hours (9:00 to 17:00)".
    case dayHours(DateInterval)
}

public extension PlanningDay {
    /// The length of `draft`, the form of the new `item`, once its kind
    /// becomes a break when `isBreak`, otherwise a block. A length drawn by a
    /// drag or stretched by the keys stays. One that was not drawn becomes
    /// the new kind's default from the draft's start, see
    /// ``defaultMinutes(isBreak:of:from:until:lastBreakMinutes:)``, with
    /// `lastBreakMinutes`, the last break length used, or `nil` for none.
    /// When the end of the free time, or a block's next time off, cuts that
    /// default under ``DayPlanner/step``, as after Start moved past the free
    /// time, the draft keeps its length, so it never becomes 0. A default
    /// that is short uncut, such as a last break of 5 minutes, stays.
    func minutes(
        choosing isBreak: Bool, in draft: PlanDraft, for item: NewPlanItem, lastBreakMinutes: Int?,
    ) -> Int {
        guard item.minutes == nil else { return draft.minutes }
        let minutes = defaultMinutes(
            isBreak: isBreak, of: draft.workspace, from: draft.start, until: item.end,
            lastBreakMinutes: lastBreakMinutes,
        )
        let uncut = isBreak
            ? lastBreakMinutes ?? Self.newBreakMinutes
            : draft.workspace?.defaultBlockMinutes ?? WorkspaceRoster.defaultBlockMinutes
        return minutes < min(uncut, DayPlanner.step) ? draft.minutes : minutes
    }

    /// The hours a block of `workspace` over `interval` lies outside of, see
    /// ``isOutsideHours(_:of:)``: its own when it has them, otherwise the
    /// day's. `nil` inside them.
    func outsideHours(_ interval: DateInterval, of workspace: Workspace?) -> OutsideHours? {
        guard isOutsideHours(interval, of: workspace) else { return nil }
        let hours = hours(for: workspace).interval(on: plan.day, in: plan.day.calendar)
        guard let workspace, workspace.workingHours != nil else { return .dayHours(hours) }
        return .ownHours(name: workspace.name, hours)
    }

    /// What adding `draft` does to each planned block in its way, as
    /// ``DayPlan/cuts(by:)`` says, which its form names before Add. Empty
    /// when none is in the way.
    func cuts(of draft: PlanDraft) -> [PlanCut] {
        plan.cuts(by: DateInterval(start: draft.start, duration: TimeInterval(max(draft.minutes, 0) * 60)))
    }

    /// The hours the item `draft` sets up lies outside of, as
    /// ``outsideHours(_:of:)`` says for a block. `nil` for a break, which
    /// never gets the note.
    func outsideHours(of draft: PlanDraft) -> OutsideHours? {
        guard !draft.isBreak else { return nil }
        let interval = DateInterval(start: draft.start, duration: TimeInterval(max(draft.minutes, 0) * 60))
        return outsideHours(interval, of: draft.workspace)
    }

    /// The workspace the item `draft` sets up is a block of, when that
    /// workspace is off at its start, see ``isOff(_:at:)``, which its note
    /// "Acme is off at this time" names. `nil` for a break, which never gets
    /// the note, for a block with no workspace, and while it is not off.
    func offWorkspace(of draft: PlanDraft) -> Workspace? {
        guard !draft.isBreak, let workspace = draft.workspace, isOff(workspace, at: draft.start) else { return nil }
        return workspace
    }
}
