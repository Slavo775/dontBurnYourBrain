import Foundation
import SwiftData

/// What the timer is doing at a moment.
public enum TimerState: String, CaseIterable, Sendable {
    /// No block is running.
    case idle
    /// A block is running with a work or meeting entry.
    case working
    /// A block is open without a running entry, and its end moves later.
    case paused
    /// A block is running with a break entry.
    case onBreak
    /// No block is running, and a break with no block counts down. The engine
    /// never reports it, since that break is not stored. See ``IdleBreak``.
    case idleBreak

    /// Whether a block is running, working, paused or on a break.
    public var hasBlock: Bool {
        self == .working || self == .paused || self == .onBreak
    }

    /// Whether a break counts down, inside a block or with none.
    public var isBreak: Bool {
        self == .onBreak || self == .idleBreak
    }
}

/// The timer's report for one moment.
public struct TimerStatus: Equatable, Sendable {
    /// What the timer is doing.
    public let state: TimerState
    /// When the running block ends, or `nil` when no block runs. While paused
    /// it moves later with the moment asked about.
    public let plannedEnd: Date?
    /// The time left in the running block, never below zero, or `nil` when no block runs.
    public let blockTimeLeft: TimeInterval?
    /// The time left in the running break, never below zero, or `nil` when
    /// not on a break or the break has no planned length.
    public let breakTimeLeft: TimeInterval?

    /// The report when nothing runs.
    public static let idle = TimerStatus(state: .idle, plannedEnd: nil, blockTimeLeft: nil, breakTimeLeft: nil)
}

/// Why the timer engine refused an operation. Nothing was changed except settling.
public enum TimerEngineError: Error, Equatable, Sendable {
    /// The operation makes no sense in this state, such as Pause while paused.
    case notAllowed(TimerState)
    /// A length or an extension of zero minutes or less.
    case invalidMinutes
}

/// The rhythm a new block follows.
public enum BlockRhythm: Equatable {
    /// The preset of the block's workspace, or none when it has none.
    case workspaceDefault
    /// None, whatever preset the workspace has.
    case none
    /// This preset, whatever preset the workspace has.
    case preset(FocusPreset)
}

/// Decides what happens to blocks and entries when the user starts, pauses,
/// resumes, takes a break, extends, switches and ends.
///
/// The engine keeps no state of its own. The running block is the one stored
/// with state `.running`, and the running entry is the one without an end, so
/// the engine gives the same answers after a restart. Nothing is scheduled:
/// the app calls ``settle(at:)`` on a timer and at start-up, and every
/// operation settles first at the time it is given.
///
/// A block's planned end is derived, never stored: its planned start plus its
/// planned minutes plus every gap between its entries. While paused, the open
/// gap up to the moment asked about counts too, so the time left stands still.
///
/// Every operation saves the context. An operation in a state where it makes
/// no sense throws ``TimerEngineError/notAllowed(_:)`` after settling. A time
/// earlier than the stored ones (a clock moved back) is raised to the latest
/// stored time, so no entry ends before it starts and no two overlap.
public struct TimerEngine {
    /// A break's length when none is given, in minutes.
    public static let defaultBreakMinutes = 5
    /// The break lengths offered, in minutes, shortest first, on the keys 1 to 4.
    public static let breakLengthChoices = [5, 15, 30, 60]
    /// How much Extend adds when no amount is given, in minutes.
    public static let defaultExtendMinutes = 15

    let context: ModelContext

    /// An engine working on the blocks and entries in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// Applies everything that became due by `now` and reports the state at `now`.
    ///
    /// A break whose time is up ends at its planned end and a work entry starts
    /// there, or, in a block whose rhythm waits after a break, the block stays
    /// paused until ``resume(at:)``. A block past its planned end closes at the
    /// planned end, with its running entry, even when `now` is much later: time
    /// asleep or quit counts as worked up to the planned end. A break is
    /// clipped at the block's end. A paused block never times out.
    @discardableResult
    public func settle(at now: Date) throws -> TimerStatus {
        for block in try runningBlocks() {
            settle(block, at: now)
        }
        if context.hasChanges {
            try context.save()
        }
        guard let block = try runningBlocks().last else { return .idle }
        return status(of: block, at: now)
    }

    /// The running block's workspace, or `nil` when nothing runs. Call it after ``settle(at:)``.
    public func runningWorkspace() throws -> Workspace? {
        try runningBlock()?.workspace
    }

    /// The running block, or `nil` when nothing runs. Call it after ``settle(at:)``.
    public func runningBlock() throws -> TimeBlock? {
        try runningBlocks().last
    }

    /// Settles, then reports where the running block stands in its rhythm at
    /// `now`, or `nil` when no block runs or it has no rhythm. See ``FocusRhythm``.
    ///
    /// A `now` earlier than the block's stored times (a clock moved back) is
    /// raised to the latest of them, as the operations raise it, so the rhythm
    /// never runs backwards. The plan still ends at the block's planned end.
    public func rhythm(at now: Date) throws -> FocusRhythm? {
        try settle(at: now)
        guard let block = try runningBlocks().last else { return nil }
        return FocusRhythm(of: block, plannedEnd: plannedEnd(of: block, at: now), at: now)
    }

    /// Starts a block for `workspace` with a running work entry.
    ///
    /// Whatever runs ends first, at the same instant. The new block starts at
    /// `now`, or after the latest timer entry when the clock moved back. The length is
    /// `minutes`, or the workspace's default length when `nil`. The block copies
    /// the `rhythm` it is given, when there is one, and keeps it. The block
    /// and its entries name `issue` as `project` takes it, see
    /// ``Issue/linkable(for:)``. Throws ``TimerEngineError/invalidMinutes``,
    /// a ``ProjectAssignmentError`` or an ``IssueLinkError`` before changing
    /// anything.
    public func start(
        _ workspace: Workspace,
        minutes: Int? = nil,
        project: Project? = nil,
        issue: Issue? = nil,
        rhythm: BlockRhythm = .workspaceDefault,
        at now: Date,
    ) throws {
        let minutes = minutes ?? workspace.defaultBlockMinutes
        guard minutes > 0 else { throw TimerEngineError.invalidMinutes }
        try project?.checkAssignable(to: workspace)
        try issue?.checkLinkable(for: project)
        try settle(at: now)
        let start = try endRunning(at: now)
        let block = TimeBlock(workspace: workspace, plannedStart: start, plannedMinutes: minutes, state: .running)
        context.insert(block)
        block.project = project
        try block.link(fitting: issue)
        if let preset = rhythm.preset(for: workspace) {
            block.follow(preset)
        }
        begin(.work, in: block, at: start)
        try context.save()
    }

    /// Ends the running block and starts one for `workspace` at its default length.
    ///
    /// Allowed only while a block runs, paused or not.
    public func switchTo(_ workspace: Workspace, project: Project? = nil, at now: Date) throws {
        _ = try current(at: now, allowed: [.working, .paused, .onBreak])
        try start(workspace, project: project, at: now)
    }

    /// Ends the running entry. The block stays open and its end moves later
    /// until ``resume(at:)``. Allowed while working or on a break.
    public func pause(at now: Date) throws {
        let (block, _) = try current(at: now, allowed: [.working, .onBreak])
        if let open = openEntry(of: block) {
            close(open, at: now)
        }
        try context.save()
    }

    /// Starts a new work entry in the paused block. Allowed only while paused.
    public func resume(at now: Date) throws {
        let (block, _) = try current(at: now, allowed: [.paused])
        try begin(.work, in: block, at: max(now, latestTimerEnd() ?? now))
        try context.save()
    }

    /// Ends the work entry and starts a break of `minutes` inside the block.
    /// The block's end does not move. Allowed only while working.
    public func startBreak(minutes: Int = defaultBreakMinutes, at now: Date) throws {
        guard minutes > 0 else { throw TimerEngineError.invalidMinutes }
        let (block, _) = try current(at: now, allowed: [.working])
        guard let open = openEntry(of: block) else { return }
        begin(.break, in: block, at: close(open, at: now)).plannedMinutes = minutes
        try context.save()
    }

    /// Ends the break and starts a new work entry. Allowed only on a break.
    public func endBreak(at now: Date) throws {
        let (block, _) = try current(at: now, allowed: [.onBreak])
        guard let open = openEntry(of: block) else { return }
        begin(.work, in: block, at: close(open, at: now))
        try context.save()
    }

    /// Adds `minutes` to the running block's planned length, and on a break
    /// to the break's too. Allowed while a block runs, paused or not.
    ///
    /// On a break both ends move by `minutes`, so the break's countdown moves
    /// by that much, even while the break is clipped at the block's end, and
    /// the work left after the break stays the same. Throws
    /// ``TimerEngineError/invalidMinutes`` when `minutes` is zero or less, or
    /// when a new length would not fit in an `Int`.
    public func extend(by minutes: Int = defaultExtendMinutes, at now: Date) throws {
        guard minutes > 0 else { throw TimerEngineError.invalidMinutes }
        let (block, _) = try current(at: now, allowed: [.working, .paused, .onBreak])
        let (length, overflow) = block.plannedMinutes.addingReportingOverflow(minutes)
        guard !overflow else { throw TimerEngineError.invalidMinutes }
        let open = openEntry(of: block)
        if open?.kind == .break, let breakMinutes = open?.plannedMinutes {
            let (breakLength, breakOverflow) = breakMinutes.addingReportingOverflow(minutes)
            guard !breakOverflow else { throw TimerEngineError.invalidMinutes }
            open?.plannedMinutes = breakLength
        }
        block.plannedMinutes = length
        try context.save()
    }

    /// The length of a break, in minutes, read back from outside, such as
    /// the last one used: `minutes` when it is one of
    /// ``breakLengthChoices``, otherwise ``defaultBreakMinutes``.
    public static func breakLength(remembered minutes: Int) -> Int {
        breakLengthChoices.contains(minutes) ? minutes : defaultBreakMinutes
    }

    /// The break length on number `key`, 1 for the shortest, or `nil` when no length is on it.
    public static func breakLength(onKey key: Int) -> Int? {
        (1 ... breakLengthChoices.count).contains(key) ? breakLengthChoices[key - 1] : nil
    }

    /// Ends the running entry and the block now. Allowed while a block runs, paused or not.
    public func end(at now: Date) throws {
        let (block, _) = try current(at: now, allowed: [.working, .paused, .onBreak])
        if let open = openEntry(of: block) {
            close(open, at: now)
        }
        block.state = .done
        try context.save()
    }

    // MARK: - Reading the store

    /// Settles, then returns the current block when its state is in `allowed`.
    func current(at now: Date, allowed: Set<TimerState>) throws -> (TimeBlock, TimerState) {
        let status = try settle(at: now)
        guard allowed.contains(status.state), let block = try runningBlocks().last else {
            throw TimerEngineError.notAllowed(status.state)
        }
        return (block, status.state)
    }

    /// Running blocks of kind work, oldest first. More than one only in a damaged
    /// store; the newest counts as current and Start ends them all.
    private func runningBlocks() throws -> [TimeBlock] {
        let (running, work) = (TimeBlockState.running.rawValue, TimeEntryKind.work.rawValue)
        return try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.stateRaw == running && $0.kindRaw == work },
            sortBy: [SortDescriptor(\.plannedStart)],
        ))
    }

    private func openEntries() throws -> [TimeEntry] {
        try context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.end == nil }))
    }

    func openEntry(of block: TimeBlock) -> TimeEntry? {
        block.entries?.first { $0.end == nil }
    }

    private func latestEnd(of block: TimeBlock) -> Date? {
        block.entries?.compactMap(\.end).max()
    }

    /// The latest end among finished entries of the timer or of a block.
    ///
    /// A manual or calendar entry with no block may lie in the future, such
    /// as a meeting later today, and must not push the timer's start past it.
    private func latestTimerEnd() throws -> Date? {
        let timer = TimeEntrySource.timer.rawValue
        var descriptor = FetchDescriptor<TimeEntry>(
            predicate: #Predicate { ($0.sourceRaw == timer || $0.block != nil) && $0.end != nil },
            sortBy: [SortDescriptor(\.end, order: .reverse)],
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.end
    }

    // MARK: - Derived times

    /// The block's planned start and length plus every gap between its
    /// entries, and while paused the open gap up to `now`.
    func plannedEnd(of block: TimeBlock, at now: Date) -> Date {
        let planned = block.plannedStart.addingTimeInterval(TimeInterval(block.plannedMinutes) * 60)
        var paused: TimeInterval = 0
        var lastEnd = block.plannedStart
        for entry in (block.entries ?? []).sorted(by: { $0.start < $1.start }) {
            paused += max(0, entry.start.timeIntervalSince(lastEnd))
            guard let end = entry.end else { return planned.addingTimeInterval(paused) }
            lastEnd = max(lastEnd, end)
        }
        return planned.addingTimeInterval(paused + max(0, now.timeIntervalSince(lastEnd)))
    }

    private func breakEnd(of entry: TimeEntry) -> Date? {
        guard entry.kind == .break, let minutes = entry.plannedMinutes else { return nil }
        return entry.start.addingTimeInterval(TimeInterval(minutes) * 60)
    }

    func status(of block: TimeBlock, at now: Date) -> TimerStatus {
        let end = plannedEnd(of: block, at: now)
        let open = openEntry(of: block)
        let state: TimerState = switch open?.kind {
        case nil: .paused
        case .break: .onBreak
        default: .working
        }
        let breakLeft = open.flatMap(breakEnd(of:)).map { max(0, min($0, end).timeIntervalSince(now)) }
        return TimerStatus(
            state: state,
            plannedEnd: end,
            blockTimeLeft: max(0, end.timeIntervalSince(now)),
            breakTimeLeft: breakLeft,
        )
    }

    // MARK: - Changing the store

    /// Ends whatever runs at `now`, its entries and blocks, and returns where
    /// the next block starts: `now`, or after the latest timer entry when the
    /// clock moved back. Call it after ``settle(at:)``.
    func endRunning(at now: Date) throws -> Date {
        var start = now
        for entry in try openEntries() {
            start = max(start, close(entry, at: now))
        }
        for block in try runningBlocks() {
            start = max(start, latestEnd(of: block) ?? start)
            block.state = .done
        }
        return try max(start, latestTimerEnd() ?? start)
    }

    private func settle(_ block: TimeBlock, at now: Date) {
        while let open = openEntry(of: block) {
            let blockEnd = plannedEnd(of: block, at: now)
            if let breakEnd = breakEnd(of: open), breakEnd < blockEnd, breakEnd <= now {
                let end = close(open, at: breakEnd)
                // A rhythm that waits leaves the block paused, so its end moves later.
                guard !block.waitsAfterBreak else { return }
                begin(.work, in: block, at: end)
                continue
            }
            if blockEnd <= now {
                close(open, at: blockEnd)
                block.state = .done
            }
            return
        }
    }

    /// Ends `entry` at `time`, or at its start when `time` is earlier, and returns the end.
    @discardableResult
    func close(_ entry: TimeEntry, at time: Date) -> Date {
        let end = max(time, entry.start)
        entry.end = end
        return end
    }

    /// A running entry in `block`, with its workspace, project and, for work, note,
    /// and the issue of `other` or else the block's, so a break belongs to it too.
    @discardableResult
    func begin(_ kind: TimeEntryKind, in block: TimeBlock, at start: Date, like other: TimeEntry? = nil) -> TimeEntry {
        let note = kind == .work ? block.note : ""
        let entry = TimeEntry(workspace: block.workspace, start: start, end: nil, kind: kind, block: block, note: note)
        context.insert(entry)
        entry.project = block.project
        entry.issueLink = (other == nil ? block.issueLink : other?.issueLink)?.copied()
        return entry
    }
}
