import DontBurnCore
import os
import SwiftData
import SwiftUI

@main
struct DontBurnApp: App {
    /// The frozen clock of `-DontBurnFixedTime`, or `nil` for the live one.
    static let fixedTime = launchArgument("DontBurnFixedTime").flatMap(FixedTime.date(from:))

    /// The menu bar item, its panel and its menu. Kept for the life of the app.
    @State private var statusItem: StatusItemController
    /// The agent sessions, or `nil` without a bundle identifier. Kept for the life of the app.
    @State private var sessions: SessionMonitor?
    /// The Claude Code profiles and their hook. Reads nothing until Settings
    /// shows it, or the expanded panel has no session to show.
    @State private var hookSetup: HookSetup
    /// The tab the Settings window shows.
    @State private var settings: SettingsNavigation
    /// The question about time away, shared by the countdown and Settings.
    @State private var awaySettings: AwaySettings
    /// The session switcher and its shortcut, which Settings shares. Kept for the life of the app.
    @State private var sessionSwitcher: SessionSwitcherController
    /// Focus for Terminal and iTerm2, shared by the sessions and Settings.
    @State private var terminalFocus: TerminalFocus
    /// The issue trackers' sign-ins and adapters, shared by Settings and the
    /// sessions, or `nil` without a bundle identifier. With the sample data
    /// they never reach the Keychain or the network.
    @State private var trackers: TrackerConnections?
    /// Commands from outside, whose switch Settings shows. Kept for the life of the app.
    @State private var outsideCommands: OutsideCommands
    /// The working day's hours, the countdown's, which Today and Settings share.
    @State private var workingHours: WorkingHoursSetting

    /// The open store, or `nil` when it could not be opened.
    private let container: ModelContainer?
    /// The open local store, this Mac's own, or `nil` when it could not be opened.
    private let localContainer: ModelContainer?

    init() {
        let sampleData = SampleData.isRequested(by: Self.launchArgument("DontBurnSampleData"))
        // Ignored without the sample set, so it never changes the store on disk.
        let scenario = sampleData ? TimerScenario(launchArgument: Self.launchArgument("DontBurnTimerState")) : nil
        let sessionState = Self.launchArgument("DontBurnSessionState")
        let sampleSessions = sampleData ? SessionScenario(launchArgument: sessionState) : nil
        let now = Self.fixedTime ?? .now
        let container = Self.openStore(sampleData: sampleData, scenario: scenario, now: now)
        let localContainer = Self.openLocalStore(sampleSessions: sampleSessions, sampleProjects: container)
        self.container = container
        self.localContainer = localContainer
        let calendars = CalendarConnection.followed(sampleData: sampleData, local: localContainer, synced: container)
        let (countdown, awaySettings) = Self.countdown(
            container: container, calendars: calendars, scenario: scenario, now: now, sampleData: sampleData,
        )
        _awaySettings = State(initialValue: awaySettings)
        _workingHours = State(initialValue: countdown.workingHours)
        let trackers = Self.trackers(sampleData: sampleData, container: container)
        _trackers = State(initialValue: trackers)
        let mainWindow = MainWindowController(
            container: container, fixedTime: Self.fixedTime, trackers: trackers, countdown: countdown,
        )
        let (sessions, outsideCommands) = Self.startSessions(sample: sampleSessions, now: now, countdown: countdown)
        _outsideCommands = State(initialValue: outsideCommands)
        let hookSetup = HookSetup.current(standIn: Self.launchArgument("DontBurnStandInHome"))
        let settings = SettingsNavigation()
        // The sample sessions' tabs are made up, so with them no Apple event is ever sent.
        let terminalFocus = TerminalFocus(isSample: sampleData, notInstalled: Self.notInstalledStandIn)
        let sessionColumn = Self.sessionColumn(
            sessions, focus: terminalFocus, stores: (container, localContainer), trackers: trackers,
            hooks: (sampleSessions, hookSetup),
        )
        let commandBar = Self.commandBar(countdown: countdown, container: container, sampleData: sampleData)
        _sessionSwitcher = State(initialValue: Self.switcher(sessionColumn, after: commandBar, sampleData: sampleData))
        _statusItem = State(initialValue: StatusItemController(
            countdown: countdown, sessions: sessionColumn, mainWindow: mainWindow, settings: settings,
            commandBar: commandBar, calendars: calendars,
        ))
        _sessions = State(initialValue: sessions)
        _hookSetup = State(initialValue: hookSetup)
        _terminalFocus = State(initialValue: terminalFocus)
        _settings = State(initialValue: settings)
        Self.applyAppearance()
    }

    /// The countdown of this launch over `container` and `calendars`, at
    /// `now`, with the sample timer's `scenario`, and the settings of its
    /// question about time away. The sample data keeps its breaks, the
    /// question's settings and the working hours in memory, so a run with it
    /// leaves nothing in the defaults.
    private static func countdown(
        container: ModelContainer?, calendars: CalendarConnection?, scenario: TimerScenario?, now: Date,
        sampleData: Bool,
    ) -> (Countdown, AwaySettings) {
        let defaults: UserDefaults? = sampleData ? nil : .standard
        let awaySettings = AwaySettings(
            defaults: defaults,
            thresholdMinutes: launchArgument("DontBurnAwayMinutes").flatMap(AwayStandIn.thresholdMinutes(from:)),
        )
        let idleCycle = launchArgument("DontBurnSimulatedIdle").flatMap(AwayStandIn.idleCycle(from:))
        let countdown = Countdown(
            container: container, fixedTime: fixedTime, calendars: calendars,
            alerts: AlertCenter(),
            defaults: defaults,
            idleBreak: scenario?.idleBreak(at: now),
            awaySettings: awaySettings,
            idleTime: idleCycle.map { SimulatedIdleTime(launch: .now, cycle: $0) } ?? SystemIdleTime(),
            timeAway: scenario?.timeAway(at: now), meetingQuestion: scenario?.meetingQuestion(at: now),
        )
        return (countdown, awaySettings)
    }

    /// The trackers' connections of this launch, see
    /// ``TrackerConnections/current(sampleData:trelloStandIn:jiraStandIn:sampleState:)``.
    /// With the sample data and `-DontBurnJiraAddress`, the sample Jira
    /// account of `container` moves to the stand-in.
    private static func trackers(sampleData: Bool, container: ModelContainer?) -> TrackerConnections? {
        let trackers = TrackerConnections.current(
            sampleData: sampleData, trelloStandIn: launchArgument("DontBurnTrelloAddress"),
            jiraStandIn: launchArgument("DontBurnJiraAddress"), sampleState: launchArgument("DontBurnTrackerState"),
        )
        if sampleData, let context = container?.mainContext {
            trackers?.useJiraStandIn(in: context)
        }
        return trackers
    }

    /// The session column over `monitor`, with the projects and folders of
    /// `stores`, which looks the sessions' issues up through `trackers`, and
    /// reads the profiles' hooks through `hooks.setup`. With the sample
    /// sessions of `hooks.sample` it reads no hook.
    private static func sessionColumn(
        _ monitor: SessionMonitor?, focus: TerminalFocus, stores: (synced: ModelContainer?, local: ModelContainer?),
        trackers: TrackerConnections?, hooks: (sample: SessionScenario?, setup: HookSetup),
    ) -> SessionColumn {
        SessionColumn(
            monitor: monitor, focus: focus, container: stores.synced, localContainer: stores.local,
            fixedTime: fixedTime, tracker: trackers.map { $0.pickerTracker(for:scope:in:) },
        ) {
            // With the sample data no profile is read, not even in a stand-in folder.
            hooks.sample?.hooks ?? hooks.setup.currentStatuses()
        }
    }

    /// The command bar over `countdown`, or `nil` without a store: with
    /// nothing to act on there is no bar and no shortcut. The sample data
    /// keeps the shortcut's settings in memory.
    private static func commandBar(
        countdown: Countdown, container: ModelContainer?, sampleData: Bool,
    ) -> CommandBarController? {
        container.map { _ in
            CommandBarController(countdown: countdown, shortcut: ShortcutSetting(
                kind: .commandBar, defaults: sampleData ? nil : .standard, isOnByDefault: isShortcutOnByDefault,
            ))
        }
    }

    /// The session switcher over `sessions`, made after `commandBar`, so
    /// kept keys that are the bar's fall back to ⌥ Tab, and each shortcut
    /// knows the other's keys. The sample data keeps its settings in memory.
    ///
    /// With the sample data, `-DontBurnShowSwitcher YES` shows the strip at
    /// launch with the sessions of `-DontBurnSessionState`, and
    /// `-DontBurnSwitcherStep <n>` steps it on n times, so it can be looked
    /// at without the shortcut. It opens as the key window, until Escape or a
    /// click elsewhere closes it.
    private static func switcher(
        _ sessions: SessionColumn, after commandBar: CommandBarController?, sampleData: Bool,
    ) -> SessionSwitcherController {
        let switcher = SessionSwitcherController(sessions: sessions, shortcut: ShortcutSetting(
            kind: .sessionSwitcher, defaults: sampleData ? nil : .standard, isOnByDefault: isShortcutOnByDefault,
            other: commandBar?.shortcut,
        ))
        commandBar?.shortcut.other = switcher.shortcut
        // Only with the sample data, and launch arguments are read only in a Debug build.
        if sampleData, SampleData.isRequested(by: launchArgument("DontBurnShowSwitcher")) {
            // At most three digits, so nothing longer is read.
            let steps = launchArgument("DontBurnSwitcherStep").flatMap { $0.utf8.count <= 3 ? Int($0) : nil }
            switcher.showForScreenshots(steps: max(steps ?? 0, 0))
        }
        return switcher
    }

    /// The appearance `-DontBurnAppearance light` or `dark` asks for, or the system's.
    private static func applyAppearance() {
        switch launchArgument("DontBurnAppearance").flatMap(Appearance.init(rawValue:)) {
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        case nil: break
        }
    }

    /// The terminals and editors `-DontBurnNotInstalled <bundle identifiers>`
    /// names, which read as not installed, so a check removes no app.
    private static var notInstalledStandIn: Set<TerminalApp> {
        launchArgument("DontBurnNotInstalled").map(InstalledStandIn.notInstalled(from:)) ?? []
    }

    /// Whether a global shortcut, the command bar's or the session
    /// switcher's, is on until it is switched: in the Release build only.
    /// Never in a Debug build, which is always Dev, so Dev takes no shortcut
    /// by default even when its variant is missing, which ``BuildInfo`` reads
    /// as Release.
    private static var isShortcutOnByDefault: Bool {
        #if DEBUG
            false
        #else
            BuildInfo.current.variant == .release
        #endif
    }

    /// The defaults key that remembers that the presets the app comes with were added.
    private static let presetsSeededKey = "presets.seeded"

    /// The value after `-<name>` on the command line, such as `-DontBurnAppearance dark`.
    ///
    /// Only the argument domain, so a value saved with `defaults write` never
    /// applies to every launch.
    ///
    /// Always `nil` outside the Debug configuration, so a Release build never
    /// runs a frozen clock, a forced appearance, the sample data, a stand-in
    /// home folder for the Claude Code profiles, a short or simulated time away,
    /// a stand-in login item, a session switcher shown at launch, a terminal
    /// or editor that reads as not installed, a stand-in for Trello's or
    /// Jira's API, sample trackers that fail or never answer, a hook channel
    /// opened on the sample data, or a sample Out of office.
    static func launchArgument(_ name: String) -> String? {
        #if DEBUG
            UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[name] as? String
        #else
            nil
        #endif
    }

    /// The sample set in memory with `-DontBurnSampleData YES`, seeded at
    /// `now` with weeks of history before it and a day for the time review
    /// with what was sent of it,
    /// otherwise the store on disk in the folder named after the bundle
    /// identifier, with the presets the app comes with, added once.
    ///
    /// With the sample set, `scenario`, from `-DontBurnTimerState <scenario>`,
    /// also puts the timer into one of the ``TimerScenario`` states.
    ///
    /// The sample data never touches the store on disk. A store that cannot be
    /// opened is logged, and the app keeps running without one.
    private static func openStore(sampleData: Bool, scenario: TimerScenario?, now: Date) -> ModelContainer? {
        let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "store")
        do {
            if sampleData {
                let container = try ModelStore.inMemory()
                try SampleData.seed(into: container.mainContext, now: now, calendar: .current)
                try SampleData.seedHistory(into: container.mainContext, now: now, calendar: .current)
                try SampleData.seedReview(into: container.mainContext, now: now, calendar: .current)
                try SampleData.seedWorklogs(into: container.mainContext, now: now, calendar: .current)
                if let scenario {
                    try scenario.apply(to: container.mainContext, now: now)
                    log.info("Put the sample timer into the \(scenario.rawValue) state")
                }
                let count = try container.mainContext.fetchCount(FetchDescriptor<Workspace>())
                log.info("Opened the sample data in memory, \(count) workspaces")
                return container
            }
            guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
                log.error("No bundle identifier, so the store has no folder of its own and is not opened")
                return nil
            }
            let directory = StoreLocation.directory(
                bundleIdentifier: bundleIdentifier,
                applicationSupport: .applicationSupportDirectory,
            )
            let container = try ModelStore.onDisk(in: directory)
            log.info("Opened the store in its own folder")
            do {
                var isSeeded = UserDefaults.standard.bool(forKey: presetsSeededKey)
                try FocusPreset.seedDefaults(into: container.mainContext, isSeeded: &isSeeded)
                UserDefaults.standard.set(isSeeded, forKey: presetsSeededKey)
            } catch {
                // The timer works without presets, so the store stays open. The
                // rollback drops the unsaved presets, so no later save carries them.
                container.mainContext.rollback()
                log.error("The focus presets could not be added: \(error.localizedDescription)")
            }
            return container
        } catch {
            log.error("The store could not be opened: \(error.localizedDescription)")
            return nil
        }
    }

    /// The local store in memory with `-DontBurnSampleData YES`, holding the
    /// sample folders for the projects in `sampleProjects`, and those that
    /// `sampleSessions` need, and the sample calendar choices, otherwise the
    /// local store on disk next to the synced one.
    ///
    /// The sample folders are made below ``Foundation/Bundle/sampleRoot``, so no
    /// real folder shows. A local store that cannot be opened is logged, and
    /// the app keeps running without one: projects still work, without their
    /// folders.
    private static func openLocalStore(
        sampleSessions: SessionScenario?, sampleProjects: ModelContainer?,
    ) -> ModelContainer? {
        let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "store")
        guard let bundleIdentifier = Bundle.main.bundleIdentifier, let sampleRoot = Bundle.main.sampleRoot else {
            log.error("No bundle identifier, so the local store has no folder of its own and is not opened")
            return nil
        }
        do {
            if let sampleSessions {
                let container = try ModelStore.localInMemory()
                if let sampleProjects {
                    for folders in [SampleData.folders, sampleSessions.folders] {
                        try SampleData.seedFolders(
                            folders, into: container.mainContext, projects: sampleProjects.mainContext,
                            root: sampleRoot,
                        )
                    }
                    try SampleData.seedCalendarChoices(
                        into: container.mainContext, workspaces: sampleProjects.mainContext,
                    )
                }
                log.info("Opened the sample folders and calendar choices in memory")
                return container
            }
            let directory = StoreLocation.directory(
                bundleIdentifier: bundleIdentifier,
                applicationSupport: .applicationSupportDirectory,
            )
            let container = try ModelStore.localOnDisk(in: directory)
            log.info("Opened the local store in its own folder")
            return container
        } catch {
            log.error("The local store could not be opened: \(error.localizedDescription)")
            return nil
        }
    }

    var body: some Scene {
        Settings {
            SettingsView(
                container: container, localContainer: localContainer, calendars: statusItem.calendars,
                hookSetup: hookSetup,
                terminalFocus: terminalFocus, awaySettings: awaySettings,
                commandBarShortcut: statusItem.commandBar?.shortcut, switcherShortcut: sessionSwitcher.shortcut,
                alerts: statusItem.alerts, trackers: trackers, outsideCommands: outsideCommands, navigation: settings,
                workingHours: workingHours,
            )
        }
    }
}

extension DontBurnApp {
    /// Commands from outside over `countdown`, and the sessions, listening on
    /// the hook channel in the folder named after the bundle identifier,
    /// whose socket hands the commands the requests of the hook tool's `run`
    /// and `status`. With the sample data the sessions are those of `sample`
    /// at `now`, in memory, and the commands' switch stays in memory, off at
    /// every launch. The channel then opens only with
    /// `-DontBurnOutsideCommands YES`, as ``OutsideCommandsStandIn`` says, and
    /// takes only those requests, so no real session shows and commands from
    /// outside can be tried on the sample data.
    private static func startSessions(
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
                let opens = OutsideCommandsStandIn.opensChannel(
                    sampleData: true, outsideCommands: launchArgument("DontBurnOutsideCommands"),
                )
                log.info("Made the sample sessions, \(store.sessions.count) of them, channel open: \(opens)")
                monitor = SessionMonitor(sample: store, receiver: opens ? socket : nil)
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
}
