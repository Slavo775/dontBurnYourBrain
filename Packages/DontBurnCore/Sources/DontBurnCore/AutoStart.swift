import Foundation

/// Whether a planned block or break that is due starts by itself, and when,
/// as the setting "Start planned blocks" says.
///
/// With ``Setting/ask``, the default, nothing starts by itself: the app offers
/// and announces a due item, as ``DuePlan`` says. Otherwise a start counts as
/// the user's own click. An item starts only while nothing runs: a block, a
/// paused block or a break that runs is never interrupted, and the item waits
/// for it to run out. It starts only when ``DuePlan/announcements`` announce
/// it, so never on a quiet day, for a workspace that is off or for a project
/// whose time is not tracked, and never while a meeting that counts holds it.
/// A block starts only while the user is at the Mac, see ``Presence``, so
/// time away is never counted: after time away it starts at his return,
/// while it is still due. A planned break starts even while he is away,
/// because a break counts no time. An item in ``skipped`` never starts by
/// itself. An item never starts before ``since``.
///
/// A snapshot of the timer and the user at one moment: read it again at every
/// refresh. It decides, and ``TimerEngine/start(planned:byPlanAt:)`` and
/// ``TimerEngine/start(plannedBreak:at:)`` start.
public struct AutoStart: Equatable, Sendable {
    /// The setting "Start planned blocks", kept on each device.
    public enum Setting: String, CaseIterable, Sendable {
        /// Nothing starts by itself, and the app only asks. The default.
        case ask
        /// A planned item that is due when a block or a break runs out by
        /// itself starts then.
        case whenBlockEnds
        /// Every planned item that is due starts at its moment while nothing
        /// runs, and when a block or a break runs out by itself.
        case atTheirTime

        /// The setting `raw` names, as kept: ``ask`` for `nil`, for a value
        /// this version does not know, and for one longer than 16 characters.
        public init(stored raw: String?) {
            self = Self(launchArgument: raw) ?? .ask
        }

        /// The setting `raw` names, from a launch argument, or `nil` for any
        /// other value, or one longer than 16 characters, which is not read at all.
        public init?(launchArgument raw: String?) {
            guard let raw, raw.utf8.count <= 16 else { return nil }
            self.init(rawValue: raw)
        }
    }

    /// Whether the user is at the Mac.
    public enum Presence: Equatable, Sendable {
        /// Away: idle for at least the threshold of the question about time
        /// away, the screen locked, or the Mac asleep and no input since it woke.
        case away
        /// At the Mac since `since`: his first input after his last time away,
        /// or the app's launch.
        case present(since: Date)
    }

    /// How whatever ran last ended, a block or a break with nothing running.
    public struct LastRun: Equatable, Sendable {
        /// When it ended.
        public let end: Date
        /// Whether it ran out by itself, never when it was ended by hand.
        public let ranOut: Bool

        /// A run that ended at `end`, by itself when `ranOut`.
        public init(end: Date, ranOut: Bool) {
            self.end = end
            self.ranOut = ranOut
        }
    }

    /// What starts, as ``decision(in:)`` says.
    public enum Decision: Equatable {
        /// Nothing starts, and nothing waits.
        case none
        /// Nothing starts before `until`, the end of a meeting that counts and
        /// holds the due item. Read the plan again then.
        case held(until: Date)
        /// The block would start, but the user is away: it starts at his
        /// return, while it is still due.
        case waitForReturn(PlannedItem)
        /// The item starts at `moment`, which may lie a little before the plan's
        /// moment, such as the moment the block before ran out. `afterRunOut`
        /// when it starts right as the block or break before ran out by itself.
        case start(PlannedItem, moment: Date, afterRunOut: Bool)

        /// Whether an item starts.
        public var isStart: Bool {
            if case .start = self {
                true
            } else {
                false
            }
        }

        /// The identifier of the block that waits for the user's return, or `nil`.
        public var waiting: UUID? {
            if case let .waitForReturn(item) = self {
                item.timeBlock.id
            } else {
                nil
            }
        }
    }

    /// The setting.
    public var setting: Setting
    /// When the setting took its value. Nothing starts at a moment before it.
    public var since: Date
    /// What the timer does, ``TimerState/idleBreak`` while a break with
    /// nothing running counts down.
    public var timer: TimerState
    /// How whatever ran last ended, while nothing has run since, or `nil`
    /// when nothing ran since the launch.
    public var lastRun: LastRun?
    /// Whether the user is at the Mac.
    public var presence: Presence
    /// The planned items that never start by themselves: one whose start
    /// was undone, and one that was due when he ended what ran by hand,
    /// because End means stop. Each is still offered as due. The app keeps
    /// them across launches, see ``skips(readBack:at:)``.
    public var skipped: Set<UUID>

    /// The snapshot of `setting`, which took its value at `since`, with the
    /// timer doing `timer`, the last run `lastRun`, the user's `presence`,
    /// and `skipped` never starting by themselves.
    public init(
        setting: Setting, since: Date = .distantPast, timer: TimerState, lastRun: LastRun? = nil,
        presence: Presence, skipped: Set<UUID> = [],
    ) {
        self.setting = setting
        self.since = since
        self.timer = timer
        self.lastRun = lastRun
        self.presence = presence
        self.skipped = skipped
    }

    /// What starts at the moment `plan` was read at.
    ///
    /// With nothing running, the announced item due then starts at the
    /// latest of its announcement, the end of the last run and ``since``. A
    /// block waits for the user, so after time away it starts at his return.
    /// A meeting that counts and holds that moment moves it to the meeting's
    /// end. The item must still be due at that moment, and one whose moment
    /// lies ahead is held. With ``Setting/whenBlockEnds`` only an item that
    /// was due when the last run ran out by itself starts.
    public func decision(in plan: DuePlan) -> Decision {
        guard setting != .ask, timer == .idle else { return .none }
        for alert in plan.announcements where alert.date <= plan.now && !skipped.contains(alert.block) {
            if let item = Self.item(of: alert, in: plan) {
                return decision(for: item, announced: alert, in: plan)
            }
        }
        return .none
    }

    /// The announcements among `alerts` that are scheduled ahead, as today:
    /// all of them but those whose item may start by itself at its moment,
    /// whose start then says so instead.
    ///
    /// `runsOut` is when what runs now runs out, `nil` with nothing running.
    /// With ``Setting/atTheirTime`` an item whose moment comes once nothing
    /// runs may start, and with ``Setting/whenBlockEnds`` one due when what
    /// runs runs out, whose moment comes then or later. While a block is
    /// paused nothing runs out, so each is scheduled.
    public func scheduledAhead(_ alerts: [DueBlockAlert], runsOut: Date?) -> [DueBlockAlert] {
        alerts.filter { !mayStart($0, runsOut: runsOut) }
    }

    /// The blocks announced again after `then` and by the moment `plan` was
    /// read at, see ``DuePlan/reminders(since:timer:skipped:)``, but none
    /// that starts by itself instead: one that may start at its moment, see
    /// ``scheduledAhead(_:runsOut:)``, the block that waits for the user's
    /// return, and any while ``decision(in:)`` starts an item.
    public func reminders(in plan: DuePlan, since then: Date) -> [DueBlockAlert] {
        let decision = decision(in: plan)
        let due = decision.isStart ? [] : plan.reminders(since: then, timer: timer, skipped: skipped)
        return scheduledAhead(due, runsOut: nil).filter { $0.block != decision.waiting }
    }

    /// Whether a planned item may start by itself as soon as what runs now
    /// runs out at `end`: one announced by then and still due then. The
    /// notification of that end then waits for its moment, and the start's
    /// notification takes its place.
    public func startsAfterRunOut(at end: Date, in plan: DuePlan) -> Bool {
        setting != .ask && plan.announcements.contains { alert in
            !skipped.contains(alert.block) && alert.date <= end && end < alert.planned.end
        }
    }

    /// When a block, or a break with nothing running, ran out by itself
    /// between two settles: `previous`, settled at `then`, and `current`,
    /// settled at `now` with no step of the user in between. `nil` when
    /// nothing ran out, as for a block paused at `then`, which never runs out.
    public static func runOut(
        from previous: TimerStatus, at then: Date, to current: TimerStatus, at now: Date,
    ) -> Date? {
        guard current.state == .idle else { return nil }
        let end: Date? = switch previous.state {
        case .working, .onBreak: previous.plannedEnd
        case .idleBreak: previous.breakTimeLeft.map { then.addingTimeInterval($0) }
        case .idle, .paused: nil
        }
        return end.flatMap { $0 <= now ? $0 : nil }
    }

    private func decision(for item: PlannedItem, announced alert: DueBlockAlert, in plan: DuePlan) -> Decision {
        if setting == .whenBlockEnds {
            guard let lastRun, lastRun.ranOut, item.isDue(at: lastRun.end) else { return .none }
        }
        var start = max(alert.date, lastRun?.end ?? alert.date, since)
        if case .block = item {
            guard case let .present(back) = presence else { return .waitForReturn(item) }
            start = max(start, back)
        }
        // Touching meetings count as one, in order, so one pass finds the end of those that hold it.
        for meeting in plan.plan.day.busy where meeting.start <= start && start < meeting.end {
            start = meeting.end
        }
        guard start < item.plannedInterval.end else { return .none }
        guard start <= plan.now else { return .held(until: start) }
        return .start(item, moment: start, afterRunOut: lastRun.map { $0.ranOut && $0.end == start } ?? false)
    }

    private func mayStart(_ alert: DueBlockAlert, runsOut end: Date?) -> Bool {
        guard !skipped.contains(alert.block), timer != .paused else { return false }
        switch setting {
        case .ask:
            return false
        case .atTheirTime:
            return end.map { alert.date >= $0 } ?? true
        case .whenBlockEnds:
            guard let end else { return false }
            return alert.date >= end && alert.planned.start <= end && end < alert.planned.end
        }
    }

    /// The item `alert` announces, while it may start now: due, and for a
    /// block, its workspace not off. `nil` otherwise.
    private static func item(of alert: DueBlockAlert, in plan: DuePlan) -> PlannedItem? {
        switch plan.start(fromAlertOf: alert.block) {
        case let .start(block): .block(block)
        case let .takeBreak(plannedBreak): .plannedBreak(plannedBreak)
        case .notDue, .outOfOffice: nil
        }
    }
}

/// The skipped items kept across launches, each planned item's identifier
/// with its planned end, after which it is no longer due and is dropped.
public extension AutoStart {
    /// The most skipped items kept, far more than a day's plan holds.
    static let skipLimit = 64

    /// `skips` without those whose end passed at `now`, at most
    /// ``skipLimit``, those that end last.
    static func kept(_ skips: [UUID: Date], at now: Date) -> [UUID: Date] {
        let live = skips.filter { $0.value > now }.sorted { $0.value > $1.value }.prefix(skipLimit)
        return Dictionary(uniqueKeysWithValues: live.map { ($0.key, $0.value) })
    }

    /// The skipped items read back from outside, such as from the defaults:
    /// for a dictionary from UUID text, 36 characters, to dates, those
    /// entries, as ``kept(_:at:)`` keeps them. Any other entry is left out,
    /// and anything else gives none.
    static func skips(readBack value: Any?, at now: Date) -> [UUID: Date] {
        guard let stored = value as? [String: Any] else { return [:] }
        var skips: [UUID: Date] = [:]
        for (text, end) in stored where text.utf8.count == 36 {
            if let id = UUID(uuidString: text), let end = end as? Date {
                skips[id] = end
            }
        }
        return kept(skips, at: now)
    }
}

public extension PlannedItem {
    /// The record on the plan: the block, or the break.
    var timeBlock: TimeBlock {
        switch self {
        case let .block(block): block
        case let .plannedBreak(plannedBreak): plannedBreak
        }
    }
}

/// Why Undo of a start by the plan changed nothing.
public enum PlanStartUndoError: Error, Equatable, Sendable {
    /// More than ``PlanStartUndo/window`` passed since the start.
    case expired
    /// The block no longer runs: it ran out, was ended or a switch ended it.
    case notRunning
}

/// A planned block that started by itself, with what its start changed, so
/// Undo can put it back as it was planned for ``window`` from its start,
/// while it still runs, working, paused or on a break. Kept in memory only,
/// so a quit drops it. Nothing new is stored.
public struct PlanStartUndo: Equatable, Sendable {
    /// How long after its start a start by the plan can be undone.
    public static let window: TimeInterval = 5 * 60

    /// The block's identifier.
    public let block: UUID
    /// When it started.
    public let start: Date
    /// When it ends with no pause, as it started.
    public let end: Date
    /// The block as it was planned right before the start.
    let planned: PlannedFields

    /// When the block was planned to end before the start, so until when it is due again after Undo.
    public var plannedEnd: Date {
        planned.plannedStart.addingTimeInterval(TimeInterval(planned.plannedMinutes) * 60)
    }

    /// When Undo is no longer offered.
    public var closes: Date {
        start.addingTimeInterval(Self.window)
    }

    /// Whether Undo is still offered at `now`, before ``closes``.
    public func isOpen(at now: Date) -> Bool {
        now < closes
    }
}

/// Every field of a planned block that ``TimerEngine/start(planned:at:)``
/// changes, its rhythm's copy too, as it was before the start.
struct PlannedFields: Equatable, Sendable {
    let plannedStart: Date
    let plannedMinutes: Int
    let keptPlannedStart: Date?
    let keptPlannedMinutes: Int?
    let focusMinutes: Int
    let breakMinutes: Int
    let longBreakMinutes: Int
    let roundsBeforeLongBreak: Int
    let resumesAfterBreak: Bool

    init(_ block: TimeBlock) {
        plannedStart = block.plannedStart
        plannedMinutes = block.plannedMinutes
        keptPlannedStart = block.keptPlannedStart
        keptPlannedMinutes = block.keptPlannedMinutes
        focusMinutes = block.focusMinutes
        breakMinutes = block.breakMinutes
        longBreakMinutes = block.longBreakMinutes
        roundsBeforeLongBreak = block.roundsBeforeLongBreak
        resumesAfterBreak = block.resumesAfterBreak
    }

    /// Puts these fields back on `block`, which is planned again.
    func restore(on block: TimeBlock) {
        block.state = .planned
        block.plannedStart = plannedStart
        block.plannedMinutes = plannedMinutes
        block.keptPlannedStart = keptPlannedStart
        block.keptPlannedMinutes = keptPlannedMinutes
        block.focusMinutes = focusMinutes
        block.breakMinutes = breakMinutes
        block.longBreakMinutes = longBreakMinutes
        block.roundsBeforeLongBreak = roundsBeforeLongBreak
        block.resumesAfterBreak = resumesAfterBreak
    }
}

public extension TimerEngine {
    /// Starts the planned `block` at `moment` as ``start(planned:at:)``
    /// does, for the setting "Start planned blocks", and returns what undoes
    /// it. Throws as ``start(planned:at:)`` throws, before anything changes.
    func start(planned block: TimeBlock, byPlanAt moment: Date) throws -> PlanStartUndo {
        let block = try DayPlanner.planned(block, in: context)
        let planned = PlannedFields(block)
        try start(planned: block, at: moment)
        let end = block.plannedStart.addingTimeInterval(TimeInterval(block.plannedMinutes) * 60)
        return PlanStartUndo(block: block.id, start: block.plannedStart, end: end, planned: planned)
    }

    /// Settles at `now`, then puts the block `start` started back exactly
    /// as it was planned, so it is due again until its planned end, and
    /// deletes every entry of it, work, breaks and meetings alike, so no time
    /// is counted. Changes made to it since, such as its issue, stay.
    /// Throws ``PlanStartUndoError/expired`` after ``PlanStartUndo/window``,
    /// and ``PlanStartUndoError/notRunning`` once the block no longer runs,
    /// both before anything changes.
    func undo(_ start: PlanStartUndo, at now: Date) throws {
        try settle(at: now)
        guard start.isOpen(at: now) else { throw PlanStartUndoError.expired }
        guard let block = try runningBlock(), block.id == start.block else { throw PlanStartUndoError.notRunning }
        for entry in block.entries ?? [] {
            context.delete(entry)
        }
        start.planned.restore(on: block)
        try context.save()
    }
}
