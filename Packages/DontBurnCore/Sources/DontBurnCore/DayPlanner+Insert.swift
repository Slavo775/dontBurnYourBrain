import Foundation
import SwiftData

/// What adding an item over a planned block does to that block, see
/// ``DayPlan/cuts(by:)``: the parts of it that stay, before and after the
/// new item, and the minutes of each part dropped for being shorter than
/// ``DayPlanner/step`` in whole minutes, as ``DayPlanner/partMinutes(of:)``
/// counts it.
public struct PlanCut {
    /// What becomes of the block.
    public enum Effect: Equatable, Sendable {
        /// Both parts stay, before and after the new item.
        case split
        /// One part stays.
        case shorten
        /// No part stays, and the block goes.
        case replace
    }

    /// The planned block in the way.
    public let block: TimeBlock
    /// The part before the new item that stays, from the block's planned start, or `nil`.
    public let before: DateInterval?
    /// The part after the new item that stays, to the block's planned end, or `nil`.
    public let after: DateInterval?
    /// The minutes of the part before the new item, dropped for being
    /// shorter than ``DayPlanner/step`` in whole minutes, counted as
    /// ``DayPlanner/partMinutes(of:)`` counts them, or 0 when it stays or
    /// there is none.
    public let droppedBefore: Int
    /// The minutes of the part after the new item, dropped as ``droppedBefore`` is.
    public let droppedAfter: Int

    /// Split when both parts stay, shortened when one does, otherwise replaced.
    public var effect: Effect {
        switch (before, after) {
        case (.some, .some): .split
        case (nil, nil): .replace
        default: .shorten
        }
    }
}

public extension DayPlan {
    /// What a new item over `interval` does to each planned block it
    /// overlaps, by planned start: the part of a block before `interval`
    /// stays, keeping its start, and so does the part after it, each when it
    /// is at least ``DayPlanner/step`` long in whole minutes, as
    /// ``DayPlanner/partMinutes(of:)`` counts it. Empty when no planned block lies
    /// in the way. It overlaps as ``obstacle(for:)`` reads it, in whole
    /// minutes, so a block it only touches is left alone. A meeting, a
    /// planned break or the running block in the way is not looked at here:
    /// ``DayPlanner/insert(_:on:now:)`` refuses it.
    func cuts(by interval: DateInterval) -> [PlanCut] {
        blocks.filter { overlapInMinutes($0.plannedStart, $0.plannedInterval.end, interval) }.map { block in
            let time = block.plannedInterval
            let before = DateInterval(start: time.start, end: max(time.start, interval.start))
            let after = DateInterval(start: min(interval.end, time.end), end: time.end)
            let isKept = DayPlanner.isKept
            return PlanCut(
                block: block, before: isKept(before) ? before : nil, after: isKept(after) ? after : nil,
                droppedBefore: isKept(before) ? 0 : DayPlanner.partMinutes(of: before),
                droppedAfter: isKept(after) ? 0 : DayPlanner.partMinutes(of: after),
            )
        }
    }
}

/// What ``DayPlanner/insert(_:on:now:)`` changed, kept in memory only and
/// never in the store, so ``DayPlanner/undo(_:now:)`` can put the plan back.
public struct PlanInsertion {
    /// The new item.
    public let item: PlannedItem
    /// The day it was planned on.
    let day: MeetingDay
    /// Each planned block in the way, as it was right before the insert.
    let before: [PlanRecord]
    /// Every record the insert left, as it left it: the blocks cut, the
    /// copies that took a part after, and the new item.
    let after: [PlanRecord]

    /// Whether it split, shortened or replaced a planned block. Only such an
    /// insert is undone: a plain add is not.
    public var changesBlocks: Bool {
        !before.isEmpty
    }
}

public extension DayPlanner {
    /// Adds `draft` on `day` at `now`, a block or a break, as
    /// ``add(_:on:now:)`` does, and cuts each planned block in its way as
    /// ``DayPlan/cuts(by:)`` says. Returns what changed, which
    /// ``undo(_:now:)`` puts back.
    ///
    /// A block split in two keeps its record for the part before, and a copy
    /// takes the part after: the same workspace, project, issue, rhythm,
    /// preset and note, the issue as it was linked, in a link of its own. A
    /// block with one part left keeps its record for that part, and one with
    /// none left is removed. Each part keeps its start, and its length is
    /// counted as ``partMinutes(of:)`` counts it, so it ends in the minute
    /// its time does. A due block whose part before stays keeps its
    /// start, so it stays due. A meeting, a planned break, taken or not, or
    /// the running block in the way is refused with
    /// ``DayPlanError/inTheWay(_:)``, as any add is, so the running block is
    /// never split. Throws before changing anything.
    @discardableResult
    func insert(_ draft: PlanDraft, on day: MeetingDay, now: Date) throws -> PlanInsertion {
        if !draft.isBreak {
            guard let workspace = draft.workspace else { throw DayPlanError.noWorkspace }
            try draft.project?.checkAssignable(to: workspace)
            try draft.issue?.checkLinkable(for: draft.project)
        }
        try check(
            draft.start, minutes: draft.minutes, on: day, now: now, ignoring: nil, isBreak: draft.isBreak,
            passesBlocks: true,
        )
        let interval = DateInterval(start: draft.start, duration: TimeInterval(draft.minutes) * 60)
        let cuts = try DayPlan(day, in: context, now: now).cuts(by: interval)
        // An insert into a part is a change by hand, so every part forgets first, and an undo keeps that.
        for cut in cuts {
            try forgetRoom(of: cut.block)
        }
        let before = cuts.map { PlanRecord($0.block) }
        let parts = cuts.flatMap(cut)
        let item: PlannedItem = if !draft.isBreak, let workspace = draft.workspace {
            try .block(plan(draft, in: workspace))
        } else {
            .plannedBreak(planBreak(at: draft.start, minutes: draft.minutes, name: draft.name))
        }
        try context.save()
        let made = switch item {
        case let .block(block), let .plannedBreak(block): block
        }
        return PlanInsertion(item: item, day: day, before: before, after: (parts + [made]).map(PlanRecord.init))
    }

    /// Puts the plan back as it was before `insertion`, at `now`: each block
    /// it cut gets its planned start and length back, one it removed comes
    /// back with its own identifier and fields, and the copies and the new
    /// item go.
    ///
    /// Refused with ``DayPlanError/insertChanged`` when a record the insert
    /// left changed since, such as the new item or a copy started, moved,
    /// edited or removed, or a block it cut started or changed, and when the
    /// workspace of a block it removed is gone. Refused with
    /// ``DayPlanError/inTheWay(_:)`` when another planned item took part of
    /// the time a block gets back, in whole minutes, as
    /// ``DayPlan/obstacle(for:)`` reads it. A project, a preset or a tracker
    /// account deleted since is left out of a block that comes back, as
    /// deleting it leaves it out of every block. Nothing changes when it throws.
    func undo(_ insertion: PlanInsertion, now: Date) throws {
        let ids = (insertion.before + insertion.after).map(\.id)
        let stored = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { ids.contains($0.id) }))
        let byID = Dictionary(stored.map { ($0.id, $0) }) { first, _ in first }
        let left = Set(insertion.after.map(\.id))
        let removed = insertion.before.filter { !left.contains($0.id) }
        guard insertion.after.allSatisfy({ byID[$0.id].map(PlanRecord.init) == $0 }),
              removed.allSatisfy({ byID[$0.id] == nil })
        else { throw DayPlanError.insertChanged }
        let own = Set(stored.map(\.persistentModelID))
        let plan = try DayPlan(insertion.day, in: context, now: now)
        for record in insertion.before {
            let time = record.interval
            let isInTheWay = { (other: TimeBlock) in
                !own.contains(other.persistentModelID)
                    && overlapInMinutes(other.plannedStart, other.plannedInterval.end, time)
            }
            if let other = plan.blocks.first(where: isInTheWay) {
                throw DayPlanError.inTheWay(.plannedBlock(other.plannedInterval))
            }
            if let other = plan.breaks.first(where: isInTheWay) {
                throw DayPlanError.inTheWay(.plannedBreak(other.plannedInterval))
            }
        }
        let comebacks = try removed.map(comeback)
        for record in insertion.after where !insertion.before.contains(where: { $0.id == record.id }) {
            if let block = byID[record.id] {
                context.delete(block)
            }
        }
        for record in insertion.before {
            if let block = byID[record.id] {
                block.plannedStart = record.start
                block.plannedMinutes = record.minutes
            }
        }
        for comeback in comebacks {
            _ = comeback()
        }
        try context.save()
    }

    /// Cuts `cut`'s block as it says, unsaved, and returns the records left
    /// of it: the block, and its copy for the part after when it was split.
    private func cut(_ cut: PlanCut) -> [TimeBlock] {
        let block = cut.block
        switch (cut.before, cut.after) {
        case let (before?, after?):
            block.plannedMinutes = Self.partMinutes(of: before)
            let copy = TimeBlock(
                workspace: block.workspace, plannedStart: after.start, plannedMinutes: Self.partMinutes(of: after),
            )
            context.insert(copy)
            copy.take(from: block)
            return [block, copy]
        case let (before?, nil):
            block.plannedMinutes = Self.partMinutes(of: before)
            return [block]
        case let (nil, after?):
            block.plannedStart = after.start
            block.plannedMinutes = Self.partMinutes(of: after)
            return [block]
        case (nil, nil):
            context.delete(block)
            return []
        }
    }

    /// What brings back the block or break `record` was taken of before an
    /// insert or an adjustment for meetings removed it, and returns it,
    /// found first, so nothing changes when it throws
    /// ``DayPlanError/insertChanged`` for a block's workspace gone since.
    internal func comeback(_ record: PlanRecord) throws -> () -> TimeBlock {
        let workspace = try fetched(Workspace.self, record.workspace, \.id)
        guard workspace != nil || record.kind == TimeEntryKind.break.rawValue else {
            throw DayPlanError.insertChanged
        }
        let project = try fetched(Project.self, record.project, \.id)
        let preset = try fetched(FocusPreset.self, record.preset, \.id)
        let account = try fetched(TrackerAccount.self, record.account, \.id)
        return {
            let block = TimeBlock(workspace: workspace, plannedStart: record.start, plannedMinutes: record.minutes)
            block.id = record.id
            block.kindRaw = record.kind
            block.note = record.note
            block.focusMinutes = record.rhythm.focus
            block.breakMinutes = record.rhythm.pause
            block.longBreakMinutes = record.rhythm.longPause
            block.roundsBeforeLongBreak = record.rhythm.rounds
            block.resumesAfterBreak = record.rhythm.resumes
            record.restore(on: block)
            context.insert(block)
            block.project = project
            block.focusPreset = preset
            // Not through `link(_:from:)`: it comes back with the issue as it was linked.
            block.issueLink = record.issue.map { IssueLink($0, from: account) }
            return block
        }
    }

    /// The model of `type` whose identifier at `key` is `id`, or `nil` for
    /// none or no `id`.
    private func fetched<Model: PersistentModel>(
        _: Model.Type, _ id: UUID?, _ key: KeyPath<Model, UUID>,
    ) throws -> Model? {
        guard let id else { return nil }
        // ponytail: reads every model of the type, a handful of workspaces,
        // projects, presets or accounts. Fetch by a predicate if they pile up.
        return try context.fetch(FetchDescriptor<Model>()).first { $0[keyPath: key] == id }
    }

    /// Whether a part cut from a planned block stays: when it is at least
    /// ``step`` long in whole minutes, as ``partMinutes(of:)`` counts it, so
    /// a part Today shows as a full step is kept even when its seconds fall
    /// short of one.
    internal static func isKept(_ part: DateInterval) -> Bool {
        partMinutes(of: part) >= step
    }

    /// The length a part of a planned block that starts where `interval`
    /// starts is stored with: the whole minutes from the minute its start
    /// lies in to the minute its end lies in. So the part ends in the minute
    /// `interval` ends in, read as ``Foundation/Date/startOfMinute`` reads
    /// it, and never a minute into what starts there, as a length rounded to
    /// the nearest minute could when the two lie at different seconds.
    internal static func partMinutes(of interval: DateInterval) -> Int {
        Int((interval.end.startOfMinute.timeIntervalSince(interval.start.startOfMinute) / 60).rounded())
    }
}

/// A planned block's fields at one moment, kept in memory, so an undo can
/// tell whether it changed since, and bring it back once removed.
struct PlanRecord: Equatable {
    /// A block's rhythm, see ``SchemaV12/TimeBlock/focusMinutes``.
    struct Rhythm: Equatable {
        let focus: Int
        let pause: Int
        let longPause: Int
        let rounds: Int
        let resumes: Bool
    }

    let id: UUID
    let start: Date
    let minutes: Int
    let state: String
    let kind: String
    let note: String
    let rhythm: Rhythm
    let workspace: UUID?
    let project: UUID?
    let preset: UUID?
    let issue: Issue?
    let account: UUID?
    /// What it remembers of meetings, see ``SchemaV15/TimeBlock/roomOriginalID``.
    let roomOriginalID: UUID?
    let roomOriginalStart: Date?
    let roomOriginalMinutes: Int?
    let roomMeetingKeys: String?
    let roomUndoneKeys: String?

    init(_ block: TimeBlock) {
        id = block.id
        start = block.plannedStart
        minutes = block.plannedMinutes
        state = block.stateRaw
        kind = block.kindRaw
        note = block.note
        rhythm = Rhythm(
            focus: block.focusMinutes, pause: block.breakMinutes, longPause: block.longBreakMinutes,
            rounds: block.roundsBeforeLongBreak, resumes: block.resumesAfterBreak,
        )
        workspace = block.workspace?.id
        project = block.project?.id
        preset = block.focusPreset?.id
        issue = block.issueLink?.issue
        account = block.issueLink?.trackerAccount?.id
        roomOriginalID = block.roomOriginalID
        roomOriginalStart = block.roomOriginalStart
        roomOriginalMinutes = block.roomOriginalMinutes
        roomMeetingKeys = block.roomMeetingKeys
        roomUndoneKeys = block.roomUndoneKeys
    }

    /// Puts its planned time, its state and what it remembers of meetings
    /// back on `block`: every field an adjustment for meetings changes.
    func restore(on block: TimeBlock) {
        block.plannedStart = start
        block.plannedMinutes = minutes
        block.stateRaw = state
        block.roomOriginalID = roomOriginalID
        block.roomOriginalStart = roomOriginalStart
        block.roomOriginalMinutes = roomOriginalMinutes
        block.roomMeetingKeys = roomMeetingKeys
        block.roomUndoneKeys = roomUndoneKeys
    }

    /// From its planned start for its planned minutes, none when they are zero or less.
    var interval: DateInterval {
        DateInterval(start: start, duration: TimeInterval(max(minutes, 0)) * 60)
    }
}

extension TimeBlock {
    /// Takes the project, the issue, the rhythm, the preset and the note of
    /// `block` as they are, as a part of it.
    func take(from block: TimeBlock) {
        // Not through `assign(_:)`: a part keeps the project even when it is no longer tracked.
        project = block.project
        // Nor through `link(_:from:)`: a part keeps the issue as it was linked.
        issueLink = block.issueLink?.copied()
        focusPreset = block.focusPreset
        focusMinutes = block.focusMinutes
        breakMinutes = block.breakMinutes
        longBreakMinutes = block.longBreakMinutes
        roundsBeforeLongBreak = block.roundsBeforeLongBreak
        resumesAfterBreak = block.resumesAfterBreak
        note = block.note
    }
}
