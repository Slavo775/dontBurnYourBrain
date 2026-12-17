import Foundation
import SwiftData

/// Why the day plan refused a change, or a start. Nothing was changed.
public enum DayPlanError: Error, Equatable, Sendable {
    /// A length of zero minutes or less.
    case invalidMinutes
    /// A planned break's length of zero minutes or less.
    case breakInvalidMinutes
    /// The block would start before the moment it is added or moved.
    case startInPast
    /// The planned break would start before the moment it is added or moved.
    case breakStartInPast
    /// A change of length would end the block at or before the moment of the change.
    case endInPast
    /// A change of length would end the planned break at or before the
    /// moment of the change.
    case breakEndInPast
    /// The block would not lie inside the day it is planned on, from its
    /// midnight to the next.
    case outsideDay
    /// The planned break would not lie inside the day it is planned on,
    /// from its midnight to the next.
    case breakOutsideDay
    /// Something takes part of the block's time.
    case inTheWay(DayPlan.Obstacle)
    /// The block is not planned any longer: it was started, or removed.
    case notPlanned
    /// The planned break is not planned any longer: it was removed, or, for
    /// a start, started already.
    case breakNotPlanned
    /// A block was asked for with no workspace to plan it in.
    case noWorkspace
    /// An insert, or an adjustment for meetings, cannot be undone: what it
    /// left changed since, see ``DayPlanner/undo(_:now:)`` and ``DayPlanner/undo(_:)``.
    case insertChanged
}

/// Adds, moves, changes the length of and removes planned blocks and
/// planned breaks.
///
/// A planned block is a ``SchemaV12/TimeBlock`` of kind work whose state is
/// planned, in a workspace, and may name a project, an issue and a rhythm. A
/// planned break is one of kind break, with its name as its note. Neither ever
/// overlaps a meeting that counts, another planned item or the running
/// block, it is never added or moved to start before the moment of the
/// change, a change of length never ends it at or before that moment, and it
/// lies inside the day it is planned on, which the ``MeetingDay`` given names.
/// Working hours limit none of it: an item may lie outside them. Touching
/// is not overlapping, read in the whole minutes the plan shows, see
/// ``DayPlan/obstacle(for:)``. Every change reads the store again at the moment it is
/// given, refuses before changing anything, and saves the context. A change
/// by hand to a part that meetings made of a block or break makes every part
/// of it forget, see ``makeRoom(for:now:)``, so nothing joins back later. Nothing
/// here starts a block: ``TimerEngine/start(planned:at:)`` does, when the user
/// asks, or as ``AutoStart`` says.
public struct DayPlanner {
    /// The step a planned block moves and changes its length by, in
    /// minutes: a drag lands on it, and a key moves by one.
    public static let step = 15

    let context: ModelContext

    /// A planner working on the blocks in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// `minutes` rounded to the nearest whole ``step``, where a drag lands.
    public static func snapped(_ minutes: Double) -> Int {
        Int((minutes / Double(step)).rounded()) * step
    }

    /// Plans a block for `workspace` from `start`, on `day`, and returns it.
    ///
    /// The length is `minutes`, or the workspace's default length when `nil`.
    /// The block names `project` and `issue` as ``TimerEngine/start(_:minutes:project:issue:rhythm:note:at:)``
    /// names them, and keeps `note` as ``Swift/String/savedNote`` says.
    /// `rhythm` is settled now: the workspace's default is its preset at this
    /// moment, or none, so a later change of the workspace's default leaves
    /// the block alone. Throws a ``DayPlanError``, a ``ProjectAssignmentError``
    /// or an ``IssueLinkError`` before changing anything.
    @discardableResult
    public func add(
        _ workspace: Workspace,
        at start: Date,
        minutes: Int? = nil,
        project: Project? = nil,
        issue: Issue? = nil,
        rhythm: BlockRhythm = .workspaceDefault,
        note: String = "",
        on day: MeetingDay,
        now: Date,
    ) throws -> TimeBlock {
        let minutes = minutes ?? workspace.defaultBlockMinutes
        try project?.checkAssignable(to: workspace)
        try issue?.checkLinkable(for: project)
        try check(start, minutes: minutes, on: day, now: now, ignoring: nil)
        let block = try plan(PlanDraft(
            isBreak: false, start: start, minutes: minutes, workspace: workspace, project: project, issue: issue,
            rhythm: rhythm, name: note,
        ), in: workspace)
        try context.save()
        return block
    }

    /// Puts the block of `draft` in `workspace`, planned as
    /// ``add(_:at:minutes:project:issue:rhythm:note:on:now:)`` says, with
    /// the draft's name as its note, into the context and returns it,
    /// unsaved. Its project and issue were checked already, so neither
    /// throws then.
    func plan(_ draft: PlanDraft, in workspace: Workspace) throws -> TimeBlock {
        let block = TimeBlock(workspace: workspace, plannedStart: draft.start, plannedMinutes: draft.minutes)
        block.note = draft.name.savedNote
        context.insert(block)
        try block.assign(draft.project)
        try block.link(fitting: draft.issue)
        if let preset = draft.rhythm.preset(for: workspace) {
            block.follow(preset)
        }
        return block
    }

    /// Adds `draft` on `day` at `now`, a block or a break, with the draft's
    /// note, and returns it, as ``add(_:at:minutes:project:issue:rhythm:note:on:now:)``
    /// and ``addBreak(at:minutes:name:on:now:)`` do. A block with no
    /// workspace is refused with ``DayPlanError/noWorkspace``.
    @discardableResult
    public func add(_ draft: PlanDraft, on day: MeetingDay, now: Date) throws -> PlannedItem {
        if draft.isBreak {
            return try .plannedBreak(
                addBreak(at: draft.start, minutes: draft.minutes, name: draft.name, on: day, now: now),
            )
        }
        guard let workspace = draft.workspace else { throw DayPlanError.noWorkspace }
        return try .block(add(
            workspace, at: draft.start, minutes: draft.minutes, project: draft.project, issue: draft.issue,
            rhythm: draft.rhythm, note: draft.name, on: day, now: now,
        ))
    }

    /// Moves the planned `block`, or the planned break, to start at `start`,
    /// on `day`, keeping its length. A break may have been started, as it
    /// stays on the plan.
    ///
    /// Throws a ``DayPlanError`` before changing anything.
    public func move(_ block: TimeBlock, to start: Date, on day: MeetingDay, now: Date) throws {
        let block = try Self.onPlan(block, in: context)
        try check(
            start, minutes: block.plannedMinutes, on: day, now: now, ignoring: block.persistentModelID,
            isBreak: block.kind == .break,
        )
        try forgetRoom(of: block)
        block.plannedStart = start
        try context.save()
    }

    /// Changes the planned `block`'s length, or the planned break's, to
    /// `minutes`, keeping its start, on `day`, the day it is planned on.
    ///
    /// A block whose start has passed, as one that is due, may change its
    /// length too, as long as its new end lies after `now`. Throws a
    /// ``DayPlanError`` before changing anything, ``DayPlanError/endInPast``
    /// for an end at or before `now`.
    public func changeLength(of block: TimeBlock, to minutes: Int, on day: MeetingDay, now: Date) throws {
        let block = try Self.onPlan(block, in: context)
        try check(
            block.plannedStart, minutes: minutes, on: day, now: now, ignoring: block.persistentModelID,
            isBreak: block.kind == .break, keepsStart: true,
        )
        try forgetRoom(of: block)
        block.plannedMinutes = minutes
        try context.save()
    }

    /// Changes the planned `block` to `draft`, on `day`, the day it is planned on.
    ///
    /// Checked as ``add(_:at:minutes:project:issue:rhythm:note:on:now:)`` checks,
    /// before anything changes. A start left as it was may have passed, as
    /// with ``changeLength(of:to:on:now:)``. A move to another workspace drops
    /// a project of the old one, and the issue then stays as typed by hand, as
    /// ``EntryEditor/update(_:to:at:)`` does. A rhythm given is settled now,
    /// as when the block was added. The note is kept as ``Swift/String/savedNote``
    /// says. Throws a ``DayPlanError``, a ``ProjectAssignmentError`` or an
    /// ``IssueLinkError``.
    public func change(_ block: TimeBlock, to draft: PlannedBlockDraft, on day: MeetingDay, now: Date) throws {
        let block = try Self.planned(block, in: context)
        let movesWorkspace = block.workspace?.id != draft.workspace.id
        let project = movesWorkspace && draft.project?.workspace?.id != draft.workspace.id ? nil : draft.project
        let relinks = movesWorkspace || project?.id != block.project?.id || draft.issue != block.issueLink?.issue
        try project?.checkAssignable(to: draft.workspace)
        if relinks {
            try draft.issue?.checkLinkable(for: project)
        }
        let keepsStart = draft.start == block.plannedStart
        try check(
            draft.start, minutes: draft.minutes, on: day, now: now, ignoring: block.persistentModelID,
            keepsStart: keepsStart,
        )
        try forgetRoom(of: block)
        block.workspace = draft.workspace
        try block.assign(project)
        if relinks {
            try block.link(fitting: draft.issue)
        }
        if let rhythm = draft.rhythm {
            block.adopt(rhythm.preset(for: draft.workspace))
        }
        block.plannedStart = draft.start
        block.plannedMinutes = draft.minutes
        block.note = draft.note.savedNote
        try context.save()
    }

    /// Removes the planned `block`, or the planned break, from the store,
    /// whenever it lies, missed ones included. Throws
    /// ``DayPlanError/notPlanned`` for a block that is not planned any
    /// longer, and ``DayPlanError/breakNotPlanned`` for a break already
    /// removed. A break with nothing running that the removed break started goes on.
    public func remove(_ block: TimeBlock) throws {
        let block = try Self.onPlan(block, in: context)
        try forgetRoom(of: block)
        context.delete(block)
        try context.save()
    }

    /// Throws when a planned item from `start` for `minutes` breaks a rule
    /// of the plan on `day` at `now`, leaving the item `ignored` out of the
    /// planned items, and every planned block when it `passesBlocks`, as an
    /// insert does. When it `keepsStart`, as a change of length does, only
    /// its end must lie after `now`, otherwise its start must not lie before it.
    /// The item is a break when `isBreak`, otherwise a block, and a break is
    /// refused with its own case, such as ``DayPlanError/breakStartInPast``
    /// for ``DayPlanError/startInPast``.
    func check(
        _ start: Date,
        minutes: Int,
        on day: MeetingDay,
        now: Date,
        ignoring ignored: PersistentIdentifier?,
        isBreak: Bool = false,
        keepsStart: Bool = false,
        passesBlocks: Bool = false,
    ) throws {
        guard minutes > 0 else { throw isBreak ? DayPlanError.breakInvalidMinutes : .invalidMinutes }
        let interval = DateInterval(start: start, duration: TimeInterval(minutes) * 60)
        if keepsStart {
            guard interval.end > now else { throw isBreak ? DayPlanError.breakEndInPast : .endInPast }
        } else {
            guard start >= now else { throw isBreak ? DayPlanError.breakStartInPast : .startInPast }
        }
        guard interval.start >= day.bounds.start, interval.end <= day.bounds.end else {
            throw isBreak ? DayPlanError.breakOutsideDay : .outsideDay
        }
        let plan = try DayPlan(day, in: context, now: now)
        if let obstacle = plan.obstacle(to: interval, ignoring: ignored, passesBlocks: passesBlocks) {
            throw DayPlanError.inTheWay(obstacle)
        }
    }

    /// `block` as `context` holds it, read again from the store, when it is
    /// still planned there and of kind work. Throws ``DayPlanError/notPlanned``
    /// when it was started or removed meanwhile, here or in another context
    /// on this store, and for a break or a kind this version does not know.
    /// It sees only what has reached this store: two devices that both start
    /// the block before they sync are left to the sync work of phase 6.
    static func planned(_ block: TimeBlock, in context: ModelContext) throws -> TimeBlock {
        let id = block.id
        let planned = TimeBlockState.planned.rawValue
        let work = TimeEntryKind.work.rawValue
        let found = try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.id == id && $0.stateRaw == planned && $0.kindRaw == work },
        ))
        guard let fresh = found.first(where: \.isPlanned) else { throw DayPlanError.notPlanned }
        return fresh
    }
}

public extension TimerEngine {
    /// Starts the planned `block`: whatever runs ends first, at the same
    /// instant, and the planned block itself becomes the running block.
    ///
    /// Its start moves to the real start, `now` or after the latest timer
    /// entry when the clock moved back, and its length counts from there, as
    /// ``PlannedLength`` says at that start: its planned minutes, or, started
    /// late after a pause, only until its planned end. The plan as it stood
    /// right before is kept in ``SchemaV9/TimeBlock/keptPlannedStart`` and
    /// ``SchemaV9/TimeBlock/keptPlannedMinutes``, which nothing changes
    /// after, so History compares it. A work entry starts with its project,
    /// issue and note. A block with a preset copies the preset as it is now, and one
    /// whose preset was deleted keeps the copy it has. The block's state is
    /// read again from the store right before the change, so one that was
    /// started or removed meanwhile, here or in another context on this
    /// store, is refused with ``DayPlanError/notPlanned`` before anything
    /// changes. Two devices that both start it before they sync are left to
    /// the sync work of phase 6. Throws ``TimerEngineError/invalidMinutes``
    /// for a block of zero minutes or less, before anything changes too.
    func start(planned block: TimeBlock, at now: Date) throws {
        let block = try DayPlanner.planned(block, in: context)
        guard block.plannedMinutes > 0 else { throw TimerEngineError.invalidMinutes }
        try settle(at: now)
        let start = try endRunning(at: now)
        // Read after whatever ran ended at the start, so a switch from work is no pause.
        let length = try PlannedLength(
            plannedStart: block.plannedStart, plannedMinutes: block.plannedMinutes, startingAt: start,
            lastWorked: PlannedLength.lastWorked(before: start, in: context),
        )
        block.state = .running
        block.keptPlannedStart = block.plannedStart
        block.keptPlannedMinutes = block.plannedMinutes
        block.plannedStart = start
        block.plannedMinutes = length.minutes
        if let preset = block.focusPreset {
            block.follow(preset)
        }
        begin(.work, in: block, at: start)
        try context.save()
    }
}

/// A planned block as its form changes it: its workspace, project, issue,
/// rhythm, start, length and note. See ``DayPlanner/change(_:to:on:now:)``.
public struct PlannedBlockDraft: Equatable {
    /// The workspace.
    public var workspace: Workspace
    /// The project, or `nil` for none.
    public var project: Project?
    /// The issue, or `nil` for none.
    public var issue: Issue?
    /// The rhythm to follow, or `nil` to keep the one the block has.
    public var rhythm: BlockRhythm?
    /// The planned start.
    public var start: Date
    /// The planned length, in minutes.
    public var minutes: Int
    /// The note, or empty for none.
    public var note: String

    /// The draft of `block` as it is planned, keeping its rhythm, or `nil`
    /// for a block with no workspace.
    public init?(_ block: TimeBlock) {
        guard let workspace = block.workspace else { return nil }
        self.workspace = workspace
        project = block.project
        issue = block.issueLink?.issue
        rhythm = nil
        start = block.plannedStart
        minutes = block.plannedMinutes
        note = block.note
    }
}

extension TimeBlock {
    /// Follows `preset` from now on, a copy of it, or no rhythm with `nil`.
    func adopt(_ preset: FocusPreset?) {
        if let preset {
            follow(preset)
            return
        }
        focusPreset = nil
        focusMinutes = 0
        breakMinutes = 0
        longBreakMinutes = 0
        roundsBeforeLongBreak = 0
        resumesAfterBreak = true
    }
}

extension BlockRhythm {
    /// The preset a new block in `workspace` follows, or `nil` for none.
    func preset(for workspace: Workspace) -> FocusPreset? {
        switch self {
        case .workspaceDefault: workspace.focusPreset
        case .none: nil
        case let .preset(preset): preset
        }
    }
}
