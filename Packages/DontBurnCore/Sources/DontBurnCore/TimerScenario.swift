#if DEBUG
import Foundation
import SwiftData

/// A state of the timer the sample data can be put into, for screenshots and
/// for watching a short block on the live clock.
///
/// Every scenario is laid out relative to the `now` it is given, so with a
/// fixed time it looks the same on every launch.
public enum TimerScenario: String, CaseIterable, Sendable {
    /// Acme runs with 1:24 left.
    case running
    /// Acme runs with 3:27 left, in the last five minutes.
    case ending
    /// Acme is paused with 1:24 left.
    case paused
    /// Acme is on a break with 4:12 of it left.
    case onBreak = "break"
    /// Nothing runs, and the last block ended ten minutes ago.
    case idle
    /// Nothing runs, and the last block ended 15 minutes ago.
    case untracked
    /// Nothing runs, and a 15-minute break with no block has 12:30 left. Acme's
    /// block ended when the break started. See ``idleBreak(at:)``.
    case idleBreak = "idle-break"
    /// Acme runs with 1:24 left under a very long name.
    case longName = "long-name"
    /// Acme runs a six-minute block that starts at `now`, to watch on the
    /// live clock through the switch to seconds and to its end.
    case short
    /// Acme follows 25/5 and runs a two-hour block, 36 minutes in, with its
    /// first break taken, so the next one comes in 19 minutes.
    case rhythm
    /// Acme follows 25/5 and runs a two-hour block whose first break has been
    /// due for a minute and is not taken.
    case rhythmDue = "rhythm-due"
    /// Acme follows 25/5 and is on its first planned break, with 4:12 of it left.
    case rhythmBreak = "rhythm-break"
    /// Acme follows a preset of one minute of focus and one of break, and runs
    /// a six-minute block that starts at `now`, to watch two rounds on the live clock.
    case rhythmShort = "rhythm-short"
    /// As ``rhythmShort``, with a preset that waits for Resume after a break.
    case rhythmWait = "rhythm-wait"
    /// As ``running``, and the question about 25 minutes away from the Mac
    /// waits, from 32 to 7 minutes ago. See ``timeAway(at:)``.
    case away
    /// As ``idle``, so Acme's block ran out at its planned end ten minutes
    /// ago, and the question about the 25 minutes away before that waits
    /// above "Nothing running", from 35 to 10 minutes ago. See ``timeAway(at:)``.
    case awayIdle = "away-idle"
    /// As ``running``, and the panel asks about a meeting that ended in the
    /// last 30 minutes while the block worked, see ``meetingQuestion(at:)``.
    /// With the clock at 11:40 and the sample calendars, that is Acme design
    /// review, from 10:30 to 11:30.
    case meeting

    /// The scenario a launch argument's value names, such as `break` in
    /// `-DontBurnTimerState break`.
    ///
    /// The value is input from outside the app. Anything but one of the raw
    /// values, exactly, is `nil`.
    public init?(launchArgument raw: String?) {
        guard let raw, raw.utf8.count <= 16 else { return nil }
        self.init(rawValue: raw)
    }

    /// Puts the timer in `context` into this scenario at `now` and saves.
    ///
    /// Expects the sample set from ``SampleData/seed(into:now:)`` and works
    /// through ``TimerEngine``, so the blocks and entries are the ones a
    /// user's own steps would leave.
    public func apply(to context: ModelContext, now: Date) throws {
        let engine = TimerEngine(context: context)
        let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
        guard let acme = workspaces.first else { return }
        try run(acme, in: context, with: engine, now: now)
        try engine.settle(at: now)
    }

    /// Takes the steps of the scenario in `acme`, up to `now`.
    private func run(_ acme: Workspace, in context: ModelContext, with engine: TimerEngine, now: Date) throws {
        func ago(_ seconds: TimeInterval) -> Date {
            now.addingTimeInterval(-seconds)
        }

        switch self {
        case .running, .away, .meeting:
            try engine.start(acme, minutes: 120, at: ago(36 * 60))
        case .ending:
            try engine.start(acme, minutes: 60, at: ago(60 * 60 - 207))
        case .paused:
            try engine.start(acme, minutes: 120, at: ago(46 * 60))
            try engine.pause(at: ago(10 * 60))
        case .onBreak:
            try engine.start(acme, minutes: 120, at: ago(40 * 60))
            try engine.startBreak(minutes: 5, at: ago(48))
        case .idle, .awayIdle:
            try engine.start(acme, minutes: 30, at: ago(40 * 60))
        case .untracked:
            try engine.start(acme, minutes: 20, at: ago(35 * 60))
        case .idleBreak:
            try engine.start(acme, minutes: 120, at: ago(40 * 60))
            try engine.end(at: ago(150))
        case .longName:
            acme.name = "Acme Corporation International Holdings"
            try engine.start(acme, minutes: 120, at: ago(36 * 60))
        case .short:
            try engine.start(acme, minutes: 6, at: now)
        case .rhythm, .rhythmDue, .rhythmBreak, .rhythmShort, .rhythmWait:
            try runRhythm(acme, in: context, with: engine, now: now)
        }
    }

    /// Gives `workspace` the scenario's preset and starts its block with it.
    private func runRhythm(
        _ workspace: Workspace, in context: ModelContext, with engine: TimerEngine, now: Date,
    ) throws {
        if self == .rhythmShort || self == .rhythmWait {
            let preset = FocusPreset(
                name: "1/1", focusMinutes: 1, breakMinutes: 1, resumesAfterBreak: self == .rhythmShort,
            )
            context.insert(preset)
            workspace.focusPreset = preset
            try engine.start(workspace, minutes: 6, at: now)
            return
        }
        // 25/5, the first of the presets the app comes with.
        let presets = try context.fetch(FetchDescriptor<FocusPreset>())
        workspace.focusPreset = presets.first { $0.id == FocusPreset.seededIDs.first }
        let minutesIn = self == .rhythm ? 36 : 26
        try engine.start(workspace, minutes: 120, at: now.addingTimeInterval(TimeInterval(-minutesIn * 60)))
        switch self {
        case .rhythm: try engine.startBreak(minutes: 5, at: now.addingTimeInterval(-11 * 60))
        case .rhythmBreak: try engine.startBreak(minutes: 5, at: now.addingTimeInterval(-48))
        default: break
        }
    }

    /// The break with no block this scenario runs at `now`, or `nil`.
    ///
    /// Nothing stores that break, so ``apply(to:now:)`` cannot put it in the
    /// store. The app keeps it in memory.
    public func idleBreak(at now: Date) -> IdleBreak? {
        guard self == .idleBreak else { return nil }
        return IdleBreak(start: now.addingTimeInterval(-150), end: now.addingTimeInterval(750))
    }

    /// The time away whose question waits in this scenario at `now`, or `nil`.
    ///
    /// The question lives in memory, like the break with no block, so
    /// ``apply(to:now:)`` cannot store it. The app keeps it.
    public func timeAway(at now: Date) -> TimeAway? {
        switch self {
        case .away: TimeAway(start: now.addingTimeInterval(-32 * 60), end: now.addingTimeInterval(-7 * 60))
        case .awayIdle: TimeAway(start: now.addingTimeInterval(-35 * 60), end: now.addingTimeInterval(-10 * 60))
        default: nil
        }
    }

    /// The question about meetings this scenario starts with at `now`, or
    /// `nil` for the one a launch starts. It lives in memory, like the
    /// question about time away, so ``apply(to:now:)`` cannot store it.
    public func meetingQuestion(at now: Date) -> MeetingQuestion? {
        guard self == .meeting else { return nil }
        return MeetingQuestion(askedAfter: now.addingTimeInterval(-30 * 60))
    }
}
#endif
