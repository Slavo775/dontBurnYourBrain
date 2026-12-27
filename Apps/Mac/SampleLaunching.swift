import DontBurnCore
import Foundation
import SwiftData

/// What a launch with `-DontBurnSampleData YES` puts in place of the owner's
/// own data and of the Mac.
///
/// Only a Debug build has one, `SampleLaunch`, see ``DontBurnApp/sample``.
/// Release knows these questions, and carries no sample data to answer them.
@MainActor
protocol SampleLaunching {
    /// His last break notes, newest first.
    var breakNotes: [String] { get }
    /// What the check of the profiles' hooks finds, so none is read.
    var hooks: [HookStatus] { get }
    /// What answers in place of the trackers.
    var trackers: any SampleTracking { get }

    /// A store in memory with the sample set at `now`.
    func makeStore(at now: Date) throws -> ModelContainer
    /// A local store in memory, with the sample folders below `root` for the
    /// projects in `projects` and the sample calendar choices.
    func makeLocalStore(projects: ModelContainer?, root: URL) throws -> ModelContainer
    /// The sample calendars, with the choices in `local`, whose meetings may
    /// be tracked in `synced`, on the day that holds `now`.
    func makeCalendars(
        local: ModelContext, synced: ModelContext?, now: @escaping () -> Date,
    ) -> CalendarConnection
    /// The sample sessions at `now`, in memory, with folders below `root`.
    /// They listen on `socket` only when a check asks for it.
    func makeSessions(root: URL, now: Date, socket: HookSocket) throws -> SessionMonitor
    /// The agents' time of the sample sessions at `now`, on `projects`.
    func agentTime(projects: [Project], now: Date) -> AgentTimeLog

    /// The break with nothing running at `now`, when the sample timer is in one.
    func idleBreak(at now: Date) -> IdleBreak?
    /// The time away it asks about at `now`, if any.
    func timeAway(at now: Date) -> TimeAway?
    /// The meeting it asks about at `now`, if any.
    func meetingQuestion(at now: Date) -> MeetingQuestion?

    /// Shows what a check asks to look at without a shortcut, on `switcher`.
    func show(_ switcher: SessionSwitcherController)
}
