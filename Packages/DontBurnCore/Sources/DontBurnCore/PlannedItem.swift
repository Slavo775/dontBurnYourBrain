import Foundation
import SwiftData

/// An item on the day plan: a planned block of a workspace, or a planned
/// break, which names none and is never time worked.
public enum PlannedItem: Hashable, Identifiable {
    /// A planned block, a ``SchemaV10/TimeBlock`` whose state is planned.
    case block(TimeBlock)
    /// A planned break.
    case plannedBreak(PlannedBreak)

    /// The record's identifier in the store.
    public var id: PersistentIdentifier {
        switch self {
        case let .block(block): block.persistentModelID
        case let .plannedBreak(plannedBreak): plannedBreak.persistentModelID
        }
    }

    /// When it is planned to start.
    public var plannedStart: Date {
        switch self {
        case let .block(block): block.plannedStart
        case let .plannedBreak(plannedBreak): plannedBreak.plannedStart
        }
    }

    /// How long it is planned for, in minutes.
    public var plannedMinutes: Int {
        switch self {
        case let .block(block): block.plannedMinutes
        case let .plannedBreak(plannedBreak): plannedBreak.plannedMinutes
        }
    }

    /// Its time, from its planned start for its planned minutes, none when
    /// they are zero or less.
    public var plannedInterval: DateInterval {
        DateInterval(start: plannedStart, duration: max(0, TimeInterval(plannedMinutes) * 60))
    }

    /// Whether it is due at `moment`: a block as ``SchemaV10/TimeBlock/isDue(at:)``
    /// says, a break as ``SchemaV11/PlannedBreak/isDue(at:)`` does.
    public func isDue(at moment: Date) -> Bool {
        switch self {
        case let .block(block): block.isDue(at: moment)
        case let .plannedBreak(plannedBreak): plannedBreak.isDue(at: moment)
        }
    }

    /// Whether it is a block missed by `moment`, see
    /// ``SchemaV10/TimeBlock/isMissed(at:)``. A break is never missed.
    public func isMissed(at moment: Date) -> Bool {
        guard case let .block(block) = self else { return false }
        return block.isMissed(at: moment)
    }
}

public extension PlannedBreak {
    /// Its time, from its planned start for its planned minutes, none when
    /// they are zero or less.
    var plannedInterval: DateInterval {
        DateInterval(start: plannedStart, duration: max(0, TimeInterval(plannedMinutes) * 60))
    }

    /// Whether it was started, so it is offered and announced no more.
    var isStarted: Bool {
        startedAt != nil
    }

    /// Whether it is due at `moment`: never started, and from its planned
    /// start until its planned end. After that it is neither due nor missed:
    /// it stays on the plan, and nothing asks about it.
    func isDue(at moment: Date) -> Bool {
        !isStarted && plannedStart <= moment && moment < plannedInterval.end
    }
}

/// A new item on the plan as its form adds it: a block of a workspace, with
/// its project, issue and rhythm, or a break with its name. See
/// ``DayPlanner/add(_:on:now:)``.
public struct PlanDraft: Equatable {
    /// Whether it is a break, otherwise a block.
    public var isBreak: Bool
    /// The planned start.
    public var start: Date
    /// The planned length, in minutes.
    public var minutes: Int
    /// The block's workspace, or `nil` with no workspace at all.
    public var workspace: Workspace?
    /// The block's project, or `nil` for none.
    public var project: Project?
    /// The block's issue, or `nil` for none.
    public var issue: Issue?
    /// The rhythm the block follows.
    public var rhythm: BlockRhythm
    /// The break's name, or empty for none.
    public var name: String

    /// The draft of `block` as it is planned, following its workspace's rhythm.
    public init(_ block: TimeBlock) {
        self.init(
            isBreak: false, start: block.plannedStart, minutes: block.plannedMinutes, workspace: block.workspace,
            project: block.project, issue: block.issueLink?.issue, rhythm: .workspaceDefault, name: "",
        )
    }

    /// The draft of `plannedBreak` as it is planned.
    public init(_ plannedBreak: PlannedBreak) {
        self.init(
            isBreak: true, start: plannedBreak.plannedStart, minutes: plannedBreak.plannedMinutes, workspace: nil,
            project: nil, issue: nil, rhythm: .workspaceDefault, name: plannedBreak.name,
        )
    }

    init(
        isBreak: Bool, start: Date, minutes: Int, workspace: Workspace?, project: Project?, issue: Issue?,
        rhythm: BlockRhythm, name: String,
    ) {
        self.isBreak = isBreak
        self.start = start
        self.minutes = minutes
        self.workspace = workspace
        self.project = project
        self.issue = issue
        self.rhythm = rhythm
        self.name = name
    }
}

/// Free time on the plan that a click, a drag, a key or VoiceOver chose to
/// fill: where its new item starts, the length drawn, and where the free
/// time ends. See ``PlanningDay/draft(for:)``.
public struct NewPlanItem: Hashable, Identifiable {
    /// Where the new item starts.
    public let start: Date
    /// The length drawn by a drag or stretched by ⇧ and the arrow keys, in
    /// minutes, or `nil` for a click, which takes the default length.
    public let minutes: Int?
    /// Where the free time ends, which cuts a default length.
    public let end: Date
    /// Whether it opens as a break, otherwise as a block.
    public var isBreak = false

    /// Its start, which no other new item shares.
    public var id: Date {
        start
    }
}
