import DontBurnCore
import os
import SwiftData
import SwiftUI

extension DontBurnApp {
    /// Commands from outside over `countdown`, and the sessions, listening on
    /// the hook channel in the folder named after the bundle identifier,
    /// whose socket hands the commands the requests of the hook tool's `run`
    /// and `status`. With the sample data the sessions are those of `sample`
    /// at `now`, in memory, and the commands' switch stays in memory, off at
    /// every launch. The channel then opens only with
    /// `-DontBurnOutsideCommands YES`, as ``OutsideCommandsStandIn`` says, and
    /// takes only those requests, so no real session shows and commands from
    /// outside can be tried on the sample data. With
    /// `-DontBurnAgentTimeFolder <path>`, an absolute path to an existing
    /// folder, it opens too, and the sample sessions take their own events
    /// and reports and save their agent time there, for a check to read.
    static func startSessions(
        sample: SessionScenario?, now: Date, countdown: Countdown,
    ) -> (SessionMonitor?, OutsideCommands) {
        let commands = OutsideCommands(countdown: countdown, defaults: sample == nil ? .standard : nil)
        guard let bundleIdentifier = Bundle.main.bundleIdentifier, let sampleRoot = Bundle.main.sampleRoot else {
            Logger(subsystem: "", category: "sessions")
                .error("No bundle identifier, so the hook channel has no folder of its own and is not opened")
            return (nil, commands)
        }
        let applicationSupport = URL.applicationSupportDirectory
        let socket = HookSocket(url: HookChannel.url(
            bundleIdentifier: bundleIdentifier, applicationSupport: applicationSupport,
        ))
        let monitor: SessionMonitor
        if let sample {
            let log = Logger(subsystem: bundleIdentifier, category: "sessions")
            do {
                let store = try sample.store(root: sampleRoot, now: now)
                let agentTimeFolder = launchFolder("DontBurnAgentTimeFolder")
                let opens = agentTimeFolder != nil || OutsideCommandsStandIn.opensChannel(
                    sampleData: true, outsideCommands: launchArgument("DontBurnOutsideCommands"),
                )
                log.info("Made the sample sessions, \(store.sessions.count) of them, channel open: \(opens)")
                monitor = SessionMonitor(
                    sample: store, receiver: opens ? socket : nil, agentTimeFolder: agentTimeFolder,
                )
            } catch {
                log.error("The sample sessions could not be made: \(String(describing: error), privacy: .public)")
                return (nil, commands)
            }
        } else {
            monitor = SessionMonitor(
                directory: StoreLocation.directory(
                    bundleIdentifier: bundleIdentifier, applicationSupport: applicationSupport,
                ),
                receiver: socket,
            )
        }
        socket.onRequest = commands.answer
        monitor.start()
        return (monitor, commands)
    }

    /// The session column over `monitor`, with the projects and folders of
    /// `stores`, which looks the sessions' issues up through `trackers`, and
    /// reads the profiles' hooks through `hooks.setup`. With the sample
    /// sessions of `hooks.sample` it reads no hook.
    ///
    /// The monitor's agent time takes each session's project from `stores`
    /// too, and with the sample sessions it is their scenario's, which names
    /// the sample projects of `stores`.
    static func sessionColumn(
        _ monitor: SessionMonitor?, focus: TerminalFocus, stores: (synced: ModelContainer?, local: ModelContainer?),
        trackers: TrackerConnections?, hooks: (sample: SessionScenario?, setup: HookSetup),
    ) -> SessionColumn {
        monitor?.project = { sessionProject($0, in: stores) }
        monitor?.keepsTimeWithoutIssue = { projectKeepsTimeWithoutIssue($0, in: stores.synced, trackers: trackers) }
        if let sample = hooks.sample, let context = stores.synced?.mainContext {
            // Without the sample projects there is no sample agent time, and nothing else changes.
            let projects = (try? context.fetch(FetchDescriptor<Project>())) ?? []
            monitor?.showSample(sample.agentTime(projects: projects, now: fixedTime ?? .now))
        }
        return SessionColumn(
            monitor: monitor, focus: focus, container: stores.synced, localContainer: stores.local,
            fixedTime: fixedTime, tracker: trackers.map { $0.pickerTracker(for:scope:in:) },
        ) {
            // With the sample data no profile is read, not even in a stand-in folder.
            hooks.sample?.hooks ?? hooks.setup.currentStatuses()
        }
    }

    /// Whether the project with the identifier `id` in `store` keeps agent
    /// time without an issue, its tracker's through `trackers`, or `false`
    /// when there is no such project, or the store cannot be read.
    private static func projectKeepsTimeWithoutIssue(
        _ id: UUID, in store: ModelContainer?, trackers: TrackerConnections?,
    ) -> Bool {
        guard let context = store?.mainContext else { return false }
        do {
            let project = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })).first
            return project?.keepsAgentTimeWithoutIssue { trackers?.keepsTime($0) == true } == true
        } catch {
            // As for a session's project, only the error's code is logged. Without an answer no stretch is kept.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")
                .error("A project's tracker could not be read, error \((error as NSError).code)")
            return false
        }
    }

    /// The identifier of the project whose folder in `stores` holds
    /// `session`'s folder, or `nil` for none, or when the stores cannot be read.
    private static func sessionProject(
        _ session: AgentSession, in stores: (synced: ModelContainer?, local: ModelContainer?),
    ) -> UUID? {
        guard let projects = stores.synced?.mainContext, let folders = stores.local?.mainContext else { return nil }
        do {
            let all = try projects.fetch(FetchDescriptor<Project>())
            return try session.project(in: ProjectFolders(context: folders), among: all)?.id
        } catch {
            // The error may name a path, so only its code is logged. With no project no stretch is kept.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")
                .error("A session's project could not be read, error \((error as NSError).code)")
            return nil
        }
    }
}
