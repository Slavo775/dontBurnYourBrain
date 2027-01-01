import DontBurnCore
import os
import SwiftData
import SwiftUI

extension DontBurnApp {
    /// Commands from outside over `countdown`, and the sessions, with the
    /// hook channel in the folder named after the bundle identifier, whose
    /// socket hands the commands the requests of the hook tool's `run` and
    /// `status`. It opens with ``SessionMonitor/listen(whileNeededBy:or:)``.
    /// With `sample` the sessions are its own at `now`, in memory, and the
    /// commands' switch stays in memory, off at every launch. The channel then
    /// opens only when a check asks, see ``SampleLaunching/makeSessions(root:now:socket:)``.
    static func startSessions(
        sample: (any SampleLaunching)?, now: Date, countdown: Countdown,
    ) -> (SessionMonitor?, OutsideCommands) {
        let commands = OutsideCommands(countdown: countdown, defaults: sample == nil ? .standard : nil)
        guard let bundleIdentifier = Bundle.main.bundleIdentifier, let sampleRoot = Bundle.main.sampleRoot else {
            Logger.app("sessions")
                .error("No bundle identifier, so the hook channel has no folder of its own and is not opened")
            return (nil, commands)
        }
        let applicationSupport = URL.applicationSupportDirectory
        let socket = HookSocket(url: HookChannel.url(
            bundleIdentifier: bundleIdentifier, applicationSupport: applicationSupport,
        ))
        let monitor: SessionMonitor
        if let sample {
            do {
                monitor = try sample.makeSessions(root: sampleRoot, now: now, socket: socket)
            } catch {
                Logger.app("sessions")
                    .error("The sample sessions could not be made: \(String(describing: error), privacy: .public)")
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
        if monitor.isSample {
            monitor.start()
        }
        return (monitor, commands)
    }

    /// The session column over `monitor`, with the projects and folders of
    /// `stores`, which looks the sessions' issues up through `trackers`, and
    /// reads the profiles' hooks through `hooks.setup`. With the sample
    /// sessions of `hooks.sample` it reads no hook.
    ///
    /// The monitor's agent time takes each session's project from `stores`
    /// too, and with the sample sessions it is their own, which names
    /// the sample projects of `stores`.
    static func sessionColumn(
        _ monitor: SessionMonitor?, focus: TerminalFocus, stores: (synced: ModelContainer?, local: ModelContainer?),
        trackers: TrackerConnections?, hooks: (sample: (any SampleLaunching)?, setup: HookSetup),
    ) -> SessionColumn {
        let projects = SessionProjects(stores: stores) { trackers?.keepsTime($0) == true }
        monitor?.project = { projects.project(of: $0) }
        monitor?.keepsTimeWithoutIssue = { projects.keepsTimeWithoutIssue($0) }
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
}
