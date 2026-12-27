#if DEBUG
import DontBurnCore
import Foundation
import os
import SwiftData

/// A launch with `-DontBurnSampleData YES`: the sample set of Acme, Globex
/// and Personal, in memory, in the states the other launch arguments ask for.
/// It never reads or changes the store on disk, a profile, the Mac's
/// calendars, the Keychain or a tracker.
///
/// Only a Debug build has it, so Release carries neither the sample data nor
/// any of this.
struct SampleLaunch: SampleLaunching {
    /// The timer's state, from `-DontBurnTimerState <scenario>`, or `nil` for the running block.
    private let timer: TimerScenario?
    /// The sessions, from `-DontBurnSessionState <scenario>`.
    private let sessions: SessionScenario
    let trackers: any SampleTracking

    /// `nil` unless `-DontBurnSampleData` turns it on. The other arguments
    /// are ignored without it, so none changes the store on disk.
    init?() {
        guard SampleData.isRequested(by: DontBurnApp.launchArgument("DontBurnSampleData")) else { return nil }
        timer = TimerScenario(launchArgument: DontBurnApp.launchArgument("DontBurnTimerState"))
        sessions = SessionScenario(launchArgument: DontBurnApp.launchArgument("DontBurnSessionState"))
        trackers = SampleTrackers(
            state: DontBurnApp.launchArgument("DontBurnTrackerState").flatMap(SampleTrackerState.init(rawValue:)),
        )
    }

    var breakNotes: [String] {
        SampleData.breakNotes
    }

    var hooks: [HookStatus] {
        sessions.hooks
    }

    /// Seeded at `now` with weeks of history before it, a day for the time
    /// review with what was sent of it, and own tasks on two projects, one
    /// with time by the timer, by hand and from AI.
    /// `-DontBurnSampleWorkspaces <count>` adds workspaces up to that count,
    /// see ``SampleWorkspaces``.
    func makeStore(at now: Date) throws -> ModelContainer {
        let log = Logger.app("store")
        let container = try ModelStore.inMemory()
        let context = container.mainContext
        try SampleData.seed(into: context, now: now, calendar: .current)
        try SampleData.seedHistory(into: context, now: now, calendar: .current)
        try SampleData.seedReview(into: context, now: now, calendar: .current)
        try SampleData.seedWorklogs(into: context, now: now, calendar: .current)
        try SampleData.seedOwnTasks(into: context)
        try SampleData.seedTaskSources(into: context, now: now, calendar: .current)
        if let count = DontBurnApp.launchArgument("DontBurnSampleWorkspaces").flatMap(SampleWorkspaces.count(from:)) {
            try SampleWorkspaces.seed(upTo: count, into: context)
        }
        if let timer {
            try timer.apply(to: context, now: now)
            log.info("Put the sample timer into the \(timer.rawValue) state")
        }
        let count = try context.fetchCount(FetchDescriptor<Workspace>())
        log.info("Opened the sample data in memory, \(count) workspaces")
        return container
    }

    /// The sample folders are made below `root`, so no real folder shows.
    func makeLocalStore(projects: ModelContainer?, root: URL) throws -> ModelContainer {
        let container = try ModelStore.localInMemory()
        if let projects {
            for folders in [SampleData.folders, sessions.folders] {
                try SampleData.seedFolders(
                    folders, into: container.mainContext, projects: projects.mainContext, root: root,
                )
            }
            try SampleData.seedCalendarChoices(into: container.mainContext, workspaces: projects.mainContext)
        }
        Logger.app("store").info("Opened the sample folders and calendar choices in memory")
        return container
    }

    /// The sample calendars of ``SampleData/calendarReader(in:)``, with a
    /// stand-in permission that `-DontBurnCalendarAccess notAsked`,
    /// `allowed` or `refused` sets, allowed by default. So a Dev build the
    /// owner once allowed never lists his calendars in a check.
    ///
    /// `-DontBurnSampleTimeOff globex`, `every` or `half-day` adds the Out of
    /// office of that ``SampleTimeOff`` on the sample's day and the day
    /// before, Globex's of that day worked anyway, and for `every` the day off
    /// by hand in `synced`. `-DontBurnSamplePlan soon`, `due`, `meeting`,
    /// `none`, `history`, `lunch`, `evening`, `room` or `room-start` changes
    /// the sample plan in `synced` as that ``SamplePlan`` says, and serves its
    /// meeting. For `room` the meeting comes 20 seconds after the launch and
    /// goes 2 minutes after it, see ``stage(_:on:)``, and for `room-start` it
    /// is there from the launch.
    func makeCalendars(
        local: ModelContext, synced: ModelContext?, now: @escaping () -> Date,
    ) -> CalendarConnection {
        let access = CalendarAccess(launchArgument: DontBurnApp.launchArgument("DontBurnCalendarAccess"))
        let timeOff = SampleTimeOff(launchArgument: DontBurnApp.launchArgument("DontBurnSampleTimeOff"))
        if let timeOff, let synced {
            do {
                try SampleData.seedTimeOff(timeOff, into: synced, now: now(), calendar: .autoupdatingCurrent)
            } catch {
                Logger.app("calendars").error("The sample day off could not be taken: \(error.localizedDescription)")
            }
        }
        let plan = SamplePlan(launchArgument: DontBurnApp.launchArgument("DontBurnSamplePlan"))
        var meeting: CalendarEvent?
        if let plan, let synced {
            do {
                try plan.apply(to: synced, now: now())
                try plan.seedHistory(into: synced, now: now(), calendar: .autoupdatingCurrent)
                try plan.seedEvening(into: synced, now: now(), calendar: .autoupdatingCurrent)
                meeting = try plan.seedRoom(into: synced, now: now(), calendar: .autoupdatingCurrent)
            } catch {
                Logger.app("plan").error("The sample plan could not be changed: \(error.localizedDescription)")
            }
        }
        let reader = SampleData.calendarReader(
            in: .autoupdatingCurrent,
            events: (timeOff.map { SampleData.outOfOffice($0, on: now(), in: .autoupdatingCurrent) } ?? [])
                + (plan?.meetings(at: now()) ?? []) + (plan == .roomStart ? meeting.map { [$0] } ?? [] : []),
        )
        if plan == .room, let meeting {
            stage(meeting, on: reader)
        }
        return CalendarConnection(
            permission: StandInCalendarPermission(access ?? .allowed), reader: reader, context: local,
            today: (.autoupdatingCurrent, now), synced: synced,
        )
    }

    /// Adds `meeting` to the sample calendar of `reader` 20 seconds after
    /// the launch, and takes it away again 2 minutes after it, so a meeting
    /// that makes room and one that gives it back can be watched in one run,
    /// on a frozen clock too, which these timers do not read.
    private func stage(_ meeting: CalendarEvent, on reader: SampleCalendar) {
        for (delay, adds) in [(20.0, true), (120.0, false)] {
            let timer = Timer(timeInterval: delay, repeats: false) { _ in
                if adds {
                    reader.save(meeting)
                } else {
                    reader.remove(meeting.id)
                }
            }
            // Common modes, so it fires while a menu is open too.
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    /// The channel opens only with `-DontBurnOutsideCommands YES`, as
    /// ``OutsideCommandsStandIn`` says, and takes only the requests of the
    /// hook tool's `run` and `status`, so no real session shows and commands
    /// from outside can be tried on the sample data. With
    /// `-DontBurnAgentTimeFolder <path>`, an absolute path to an existing
    /// folder, it opens too, and the sample sessions take their own events
    /// and reports and save their agent time there, for a check to read.
    func makeSessions(root: URL, now: Date, socket: HookSocket) throws -> SessionMonitor {
        let store = try sessions.store(root: root, now: now)
        let agentTimeFolder = DontBurnApp.launchFolder("DontBurnAgentTimeFolder")
        let opens = agentTimeFolder != nil || OutsideCommandsStandIn.opensChannel(
            sampleData: true, outsideCommands: DontBurnApp.launchArgument("DontBurnOutsideCommands"),
        )
        Logger.app("sessions")
            .info("Made the sample sessions, \(store.sessions.count) of them, channel open: \(opens)")
        return SessionMonitor(sample: store, receiver: opens ? socket : nil, agentTimeFolder: agentTimeFolder)
    }

    func agentTime(projects: [Project], now: Date) -> AgentTimeLog {
        sessions.agentTime(projects: projects, now: now)
    }

    func idleBreak(at now: Date) -> IdleBreak? {
        timer?.idleBreak(at: now)
    }

    func timeAway(at now: Date) -> TimeAway? {
        timer?.timeAway(at: now)
    }

    func meetingQuestion(at now: Date) -> MeetingQuestion? {
        timer?.meetingQuestion(at: now)
    }

    /// `-DontBurnShowSwitcher YES` shows the strip at launch with the sample
    /// sessions, and `-DontBurnSwitcherStep <n>` steps it on n times, so it
    /// can be looked at without the shortcut. It opens as the key window,
    /// until Escape or a click elsewhere closes it.
    func show(_ switcher: SessionSwitcherController) {
        guard SampleData.isRequested(by: DontBurnApp.launchArgument("DontBurnShowSwitcher")) else { return }
        // At most three digits, so nothing longer is read.
        let steps = DontBurnApp.launchArgument("DontBurnSwitcherStep").flatMap { $0.utf8.count <= 3 ? Int($0) : nil }
        switcher.showForScreenshots(steps: max(steps ?? 0, 0))
    }
}
#endif
