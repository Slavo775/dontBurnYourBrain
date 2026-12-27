import DontBurnCore
import os
import SwiftData
import SwiftUI

@main
struct DontBurnApp: App {
    /// The frozen clock of `-DontBurnFixedTime`, or `nil` for the live one.
    static let fixedTime = launchArgument("DontBurnFixedTime").flatMap(FixedTime.date(from:))

    /// The sample data of this launch, with `-DontBurnSampleData YES`, or
    /// `nil` for the owner's own data. Always `nil` in Release, which carries none.
    private static var sample: (any SampleLaunching)? {
        #if DEBUG
        SampleLaunch()
        #else
        nil
        #endif
    }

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
    /// What brings time to the Tasks app by itself while its switch is on, or
    /// `nil` without a store or the trackers. Kept for the life of the app.
    @State private var timeWriting: TimeWriting?
    /// Commands from outside, whose switch Settings shows. Kept for the life of the app.
    @State private var outsideCommands: OutsideCommands
    /// What shows the main window when another program opens the app's own
    /// address, or `nil` without a bundle identifier. Kept for the life of the app.
    @State private var addressListener: AppAddressListener?
    /// The working day's hours, the countdown's, which Today and Settings share.
    @State private var workingHours: WorkingHoursSetting
    /// The setting "Start planned blocks", the countdown's, which Settings shows.
    @State private var startPlanned: StartPlannedSetting
    /// What gives the front back when the last window to work in closes. Kept for the life of the app.
    @State private var frontHandBack = FrontHandBackWatcher()

    /// The open store, or `nil` when it could not be opened.
    private let container: ModelContainer?
    /// Why the store is not open, or `nil` while it is.
    private let storeProblem: StoreProblem?
    /// The open local store, this Mac's own, or `nil` when it could not be opened.
    private let localContainer: ModelContainer?

    init() {
        let sample = Self.sample
        let now = Self.fixedTime ?? .now
        let (container, storeProblem) = Self.openStore(sample: sample, now: now)
        self.storeProblem = storeProblem
        let localContainer = Self.openLocalStore(sample: sample, projects: container)
        self.container = container
        self.localContainer = localContainer
        let calendars = CalendarConnection.followed(sample: sample, local: localContainer, synced: container)
        let (countdown, awaySettings) = Self.countdown(
            container: container, calendars: calendars, sample: sample, now: now,
        )
        _awaySettings = State(initialValue: awaySettings)
        _workingHours = State(initialValue: countdown.workingHours)
        _startPlanned = State(initialValue: countdown.planStarts.setting)
        let trackers = Self.trackers(sample: sample, container: container)
        _trackers = State(initialValue: trackers)
        _timeWriting = State(initialValue: Self.timeWriting(container: container, trackers: trackers))
        let (sessions, outsideCommands) = Self.startSessions(sample: sample, now: now, countdown: countdown)
        _outsideCommands = State(initialValue: outsideCommands)
        let tools = OtherTools(
            notInstalled: Self.launchArgument("DontBurnNotInstalled").map(OtherTool.notInstalled(from:)) ?? [],
        )
        let mainWindow = MainWindowController(
            container: container, fixedTime: Self.fixedTime, trackers: trackers, countdown: countdown, agents: sessions,
            tools: tools, storeProblem: storeProblem ?? .unreadable,
        )
        _addressListener = State(initialValue: AppAddressListener { mainWindow.show() })
        let hookSetup = HookSetup.current(standIn: Self.launchArgument("DontBurnStandInHome"))
        let settings = SettingsNavigation()
        // The sample sessions' tabs are made up, so with them no Apple event is ever sent.
        let terminalFocus = TerminalFocus(isSample: sample != nil, notInstalled: Self.notInstalledStandIn)
        let sessionColumn = Self.sessionColumn(
            sessions, focus: terminalFocus, stores: (container, localContainer), trackers: trackers,
            hooks: (sample, hookSetup),
        )
        let commandBar = Self.commandBar(
            countdown: countdown, trackers: trackers, container: container, sample: sample,
        )
        // Once the column follows the sessions, so it hears of the first event too.
        sessions?.listen(whileNeededBy: hookSetup, or: outsideCommands)
        _sessionSwitcher = State(initialValue: Self.switcher(sessionColumn, after: commandBar, sample: sample))
        _statusItem = State(initialValue: StatusItemController(
            countdown: countdown, sessions: sessionColumn, mainWindow: mainWindow, settings: settings,
            commandBar: commandBar, calendars: calendars, trackers: trackers, outsideCommands: outsideCommands,
            tools: tools,
        ))
        _sessions = State(initialValue: sessions)
        _hookSetup = State(initialValue: hookSetup)
        _terminalFocus = State(initialValue: terminalFocus)
        _settings = State(initialValue: settings)
        Self.applyAppearance()
    }

    /// The countdown of this launch over `container` and `calendars`, at
    /// `now`, in the state of the `sample` timer, and the settings of its
    /// question about time away. The sample data keeps its breaks, its break
    /// notes, the question's settings, the working hours, the setting "Start
    /// planned blocks" and the items that never start by themselves in
    /// memory, so a run with it leaves nothing in the defaults.
    /// `-DontBurnStartPlanned` sets that setting for one launch.
    private static func countdown(
        container: ModelContainer?, calendars: CalendarConnection?, sample: (any SampleLaunching)?, now: Date,
    ) -> (Countdown, AwaySettings) {
        let defaults: UserDefaults? = sample == nil ? .standard : nil
        let awaySettings = AwaySettings(
            defaults: defaults,
            thresholdMinutes: launchArgument("DontBurnAwayMinutes").flatMap(AwayStandIn.thresholdMinutes(from:)),
        )
        let idleTime = idleTime
        let startPlanned = StartPlannedSetting(
            defaults: defaults,
            launchValue: AutoStart.Setting(launchArgument: launchArgument("DontBurnStartPlanned")),
        )
        // A frozen clock notices no time away, so the plan's starts take him as here since the launch.
        let presence = fixedTime == nil ? Presence(idleTime: idleTime, threshold: { awaySettings.threshold }) : nil
        let countdown = Countdown(
            container: container, fixedTime: fixedTime, calendars: calendars,
            alerts: AlertCenter(),
            defaults: defaults,
            idleBreak: sample?.idleBreak(at: now),
            breakNotes: sample?.breakNotes ?? [],
            awaySettings: awaySettings,
            idleTime: idleTime,
            timeAway: sample?.timeAway(at: now), meetingQuestion: sample?.meetingQuestion(at: now),
            planStarts: PlanStarts(setting: startPlanned, presence: presence, defaults: defaults),
        )
        return (countdown, awaySettings)
    }

    /// The Mac's idle time, or the stand-in of `-DontBurnSimulatedIdle <seconds>`.
    private static var idleTime: any IdleTimeReading {
        #if DEBUG
        if let cycle = launchArgument("DontBurnSimulatedIdle").flatMap(AwayStandIn.idleCycle(from:)) {
            return SimulatedIdleTime(launch: .now, cycle: cycle)
        }
        #endif
        return SystemIdleTime()
    }

    /// The command bar over `countdown` and `trackers`, or `nil` without a
    /// store: with nothing to act on there is no bar and no shortcut. The
    /// sample data keeps the shortcut's settings in memory.
    private static func commandBar(
        countdown: Countdown, trackers: TrackerConnections?, container: ModelContainer?,
        sample: (any SampleLaunching)?,
    ) -> CommandBarController? {
        container.map { _ in
            CommandBarController(countdown: countdown, trackers: trackers, shortcut: ShortcutSetting(
                kind: .commandBar, defaults: sample == nil ? .standard : nil, isOnByDefault: isShortcutOnByDefault,
            ))
        }
    }

    /// The session switcher over `sessions`, made after `commandBar`, so
    /// kept keys that are the bar's fall back to ⌥ Tab, and each shortcut
    /// knows the other's keys. The sample data keeps its settings in memory,
    /// and may show the strip at launch, see ``SampleLaunching/show(_:)``.
    private static func switcher(
        _ sessions: SessionColumn, after commandBar: CommandBarController?, sample: (any SampleLaunching)?,
    ) -> SessionSwitcherController {
        let switcher = SessionSwitcherController(sessions: sessions, shortcut: ShortcutSetting(
            kind: .sessionSwitcher, defaults: sample == nil ? .standard : nil, isOnByDefault: isShortcutOnByDefault,
            other: commandBar?.shortcut,
        ))
        commandBar?.shortcut.other = switcher.shortcut
        sample?.show(switcher)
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
    /// opened on the sample data, sample sessions that take hook messages
    /// and save their agent time in a folder a check chose, a sample Out of
    /// office, more sample workspaces, a stand-in for the height of the
    /// panel's screen, or a setting "Start planned blocks" that is not stored.
    static func launchArgument(_ name: String) -> String? {
        #if DEBUG
        UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[name] as? String
        #else
        nil
        #endif
    }

    /// The folder ``launchArgument(_:)`` names after `-<name>`, for checks
    /// that keep their files in a temporary folder, or `nil` for none. Only
    /// an absolute path to an existing folder, at most 1024 bytes long.
    static func launchFolder(_ name: String) -> URL? {
        guard let raw = launchArgument(name), raw.utf8.count <= 1024, raw.hasPrefix("/") else { return nil }
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: raw, isDirectory: &isFolder)
        return exists && isFolder.boolValue ? URL(filePath: raw, directoryHint: .isDirectory) : nil
    }

    /// The store in memory of `sample`, seeded at `now`, otherwise the store
    /// on disk in the folder named after the bundle identifier, with the
    /// presets the app comes with, added once.
    ///
    /// The sample data never touches the store on disk. A store that cannot be
    /// opened is logged, and the app keeps running without one, saying why.
    private static func openStore(
        sample: (any SampleLaunching)?, now: Date,
    ) -> (container: ModelContainer?, problem: StoreProblem?) {
        let log = Logger.app("store")
        do {
            if let sample {
                return try (sample.makeStore(at: now), nil)
            }
            guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
                log.error("No bundle identifier, so the store has no folder of its own and is not opened")
                return (nil, .unreadable)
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
            return (container, nil)
        } catch {
            log.error("The store could not be opened: \(error.localizedDescription)")
            return (nil, StoreProblem(error))
        }
    }

    /// The local store in memory of `sample`, for the projects in
    /// `projects`, otherwise the local store on disk next to the synced one.
    ///
    /// A local store that cannot be opened is logged, and the app keeps
    /// running without one: projects still work, without their folders.
    private static func openLocalStore(
        sample: (any SampleLaunching)?, projects: ModelContainer?,
    ) -> ModelContainer? {
        let log = Logger.app("store")
        guard let bundleIdentifier = Bundle.main.bundleIdentifier, let sampleRoot = Bundle.main.sampleRoot else {
            log.error("No bundle identifier, so the local store has no folder of its own and is not opened")
            return nil
        }
        do {
            if let sample {
                return try sample.makeLocalStore(projects: projects, root: sampleRoot)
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
                alerts: statusItem.alerts, trackers: trackers, outsideCommands: outsideCommands,
                proposals: sessions?.proposals, navigation: settings, workingHours: workingHours,
                startPlanned: startPlanned,
            )
            .environment(\.storeProblem, storeProblem ?? .unreadable)
        }
    }
}
