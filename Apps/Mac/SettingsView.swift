import DontBurnCore
import SwiftData
import SwiftUI
import UserNotifications

/// A tab of the Settings window. Its name is what the defaults keep.
enum SettingsTab: String {
    case general
    case workspaces
    case rhythm
    case sessions
    case trackers
    case calendars
    case shortcuts
}

/// Which tab the Settings window shows, so a link elsewhere can choose it.
@MainActor
@Observable
final class SettingsNavigation {
    /// SwiftUI does not remember the tab of a Settings window that is told its
    /// tab, so the app does, and the window opens as it was left.
    private static let key = "settings.tab"

    /// The tab, General when none or an unknown one was kept.
    var tab = UserDefaults.standard.string(forKey: key).flatMap(SettingsTab.init(rawValue:)) ?? .general {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Self.key) }
    }
}

/// The Settings window: General, Workspaces, Rhythm, Sessions, Trackers, Calendars and Shortcuts for now.
struct SettingsView: View {
    /// The open store, or `nil` when it could not be opened.
    let container: ModelContainer?
    /// The open local store, this Mac's own, or `nil` when it could not be opened.
    let localContainer: ModelContainer?
    /// The Mac's calendars and the choices for them, or `nil` without a local store.
    let calendars: CalendarConnection?
    /// The Claude Code profiles and their hook.
    let hookSetup: HookSetup
    /// Whether macOS lets the app control each terminal.
    let terminalFocus: TerminalFocus
    /// The question about time away from the Mac.
    let awaySettings: AwaySettings
    /// The command bar's shortcut, or `nil` without a store, when there is no bar.
    let commandBarShortcut: ShortcutSetting?
    /// The session switcher's shortcut.
    let switcherShortcut: ShortcutSetting
    /// The notifications, which installing the hook asks to allow, or `nil` when the time is fixed.
    let alerts: AlertCenter?
    /// The issue trackers' sign-ins and adapters, or `nil` without a bundle identifier.
    let trackers: TrackerConnections?
    /// Commands from outside, whose switch General shows.
    let outsideCommands: OutsideCommands
    /// Whether the window proposes the agents' time, whose switch Sessions
    /// shows, or `nil` without sessions.
    let proposals: ProposalSettings?
    @Bindable var navigation: SettingsNavigation
    /// The working day's hours, which General sets.
    var workingHours = WorkingHoursSetting(defaults: nil)
    /// The setting "Start planned blocks", which General sets.
    var startPlanned = StartPlannedSetting(defaults: nil)

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralPane(
                    awaySettings: awaySettings, outsideCommands: outsideCommands,
                    instruction: hookSetup.commandInstruction, alerts: alerts, workingHours: workingHours,
                    startPlanned: startPlanned,
                )
            }
            Tab("Workspaces", systemImage: "square.grid.2x2", value: .workspaces) {
                if let container {
                    WorkspacesPane(localContainer: localContainer)
                        .modelContainer(container)
                } else {
                    ContentUnavailableView(
                        "The data could not be opened",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Workspaces can't be shown or changed right now."),
                    )
                }
            }
            Tab("Rhythm", systemImage: "clock", value: .rhythm) {
                if let container {
                    RhythmPane()
                        .modelContainer(container)
                } else {
                    ContentUnavailableView(
                        "The data could not be opened",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Presets can't be shown or changed right now."),
                    )
                }
            }
            Tab("Sessions", systemImage: "terminal", value: .sessions) {
                SessionsPane(setup: hookSetup, terminalFocus: terminalFocus, alerts: alerts, proposals: proposals)
            }
            // The prototype's check mark, as a list of issues.
            Tab("Trackers", systemImage: "checklist", value: .trackers) {
                if let container, let trackers {
                    TrackersPane(connections: trackers)
                        .modelContainer(container)
                } else {
                    ContentUnavailableView(
                        "The data could not be opened",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Trackers can't be shown or changed right now."),
                    )
                }
            }
            // Not the prototype's day icon, whose lines read as Trackers' list.
            Tab("Calendars", systemImage: "calendar", value: .calendars) {
                if let container, let calendars {
                    CalendarsPane(calendars: calendars)
                        .modelContainer(container)
                } else {
                    ContentUnavailableView(
                        "The data could not be opened",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Calendars can't be shown or changed right now."),
                    )
                }
            }
            Tab("Shortcuts", systemImage: "keyboard", value: .shortcuts) {
                ShortcutsPane(commandBar: commandBarShortcut, switcher: switcherShortcut)
            }
        }
        // The project form's Tracker row reads it too, under Workspaces.
        .environment(trackers)
        // A workspace's own hours start from the day's when they are switched on.
        .environment(workingHours)
        // One fixed size for every tab, the prototype's 760 pt, so the window
        // neither jumps between launches nor between tabs.
        .frame(width: 760, height: 470)
    }
}

/// The General tab: the working hours, the alerts' switches, whether planned
/// blocks start by themselves, the question about time away, the Start at
/// login switch, commands from outside, and the app's version at the bottom.
private struct GeneralPane: View {
    let awaySettings: AwaySettings
    let outsideCommands: OutsideCommands
    let instruction: OutsideCommandInstruction?
    let alerts: AlertCenter?
    let workingHours: WorkingHoursSetting
    @Bindable var startPlanned: StartPlannedSetting
    @State private var isNotificationRefused = false

    var body: some View {
        Form {
            WorkingHoursSection(setting: workingHours)
            AlertSection("When a block ends", kind: .blockEnd)
            AlertSection("When a break ends", kind: .breakEnd)
            AlertSection("When a focus interval ends", kind: .focusEnd)
            AlertSection("5 minutes before a block ends", kind: .warning)
            AlertSection("When a planned block or break is due", kind: .plannedBlockDue) {
                Picker("Start planned blocks", selection: $startPlanned.value) {
                    Text("Ask").tag(AutoStart.Setting.ask)
                    Text("When the block before ends").tag(AutoStart.Setting.whenBlockEnds)
                    Text("At their time").tag(AutoStart.Setting.atTheirTime)
                }
                .accessibilityLabel("Start planned blocks")
                Text("Starts only what you planned, and never a block while you're away. Undo lasts 5 minutes.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AlertSection("When a session waits for you", kind: .sessionWaiting)
            AlertSection("When a session finishes", kind: .sessionFinished)
            AwaySection(settings: awaySettings)
            if let loginItem = LoginItem.current {
                LoginItemSection(item: loginItem)
            }
            OutsideCommandsSection(commands: outsideCommands, instruction: instruction, alerts: alerts)
            if isNotificationRefused {
                Section {
                    HStack {
                        let app = Bundle.main.displayName
                        Label(
                            "Notifications are off for \(app). Allow them in System Settings → Notifications.",
                            systemImage: "exclamationmark.triangle",
                        )
                        Spacer()
                        Button("Open") {
                            // Only the pane. The app never changes the setting itself.
                            NSWorkspace.shared.open(Self.notificationSettings)
                        }
                    }
                }
            }
            Section {
                versionLine
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
        .task { await readPermission() }
        // Back from System Settings, the note follows the new answer. A task,
        // since the answer comes asynchronously and `onReceive` cannot wait.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await readPermission() }
        }
    }

    /// Version, build and variant, such as "Version 0.1.0 (1) · Dev · 1a2b3c4".
    /// The commit is shown only when the build carries one, which only Dev does.
    private var versionLine: Text {
        let info = BuildInfo.current
        let variant = info.variant.name
        if let commit = info.commit {
            return Text("Version \(info.version) (\(info.build)) · \(variant) · \(commit)")
        }
        return Text("Version \(info.version) (\(info.build)) · \(variant)")
    }

    /// The Notifications pane of System Settings.
    private static let notificationSettings = URL(
        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
    ) ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    private func readPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        isNotificationRefused = status == .denied
    }
}

/// One alert's two switches, its notification and its sound, below `extra`.
private struct AlertSection<Extra: View>: View {
    let title: LocalizedStringKey
    let kind: AlertKind
    let extra: Extra
    @AppStorage private var notifies: Bool
    @AppStorage private var plays: Bool

    init(_ title: LocalizedStringKey, kind: AlertKind, @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        self.title = title
        self.kind = kind
        self.extra = extra()
        _notifies = AppStorage(wrappedValue: AlertSettings.standard.notifications.contains(kind), kind.notificationKey)
        _plays = AppStorage(wrappedValue: AlertSettings.standard.sounds.contains(kind), kind.soundKey)
    }

    var body: some View {
        Section(title) {
            extra
            Toggle("Notification", isOn: $notifies)
                .accessibilityLabel(spoken.notification)
            Toggle("Sound (\(kind.soundName))", isOn: $plays)
                .accessibilityLabel(spoken.sound)
        }
    }

    /// What VoiceOver reads for each switch, so the pairs can be told apart.
    private var spoken: (notification: LocalizedStringKey, sound: LocalizedStringKey) {
        switch kind {
        case .blockEnd: ("When a block ends, notification", "When a block ends, sound")
        case .breakEnd: ("When a break ends, notification", "When a break ends, sound")
        case .focusEnd: ("When a focus interval ends, notification", "When a focus interval ends, sound")
        case .warning: ("5 minutes before a block ends, notification", "5 minutes before a block ends, sound")
        case .plannedBlockDue: (
                "When a planned block or break is due, notification", "When a planned block or break is due, sound",
            )
        case .sessionWaiting: ("When a session waits for you, notification", "When a session waits for you, sound")
        case .sessionFinished: ("When a session finishes, notification", "When a session finishes, sound")
        }
    }
}

/// The question about time away: its switch, and the minutes without input before it comes.
private struct AwaySection: View {
    @Bindable var settings: AwaySettings

    var body: some View {
        Section("When you're away from the Mac") {
            Toggle("Ask what the time away was", isOn: $settings.asks)
                // Named by hand, as the alerts' switches are, so VoiceOver reads it.
                .accessibilityLabel("Ask what the time away was")
            Stepper(value: $settings.thresholdMinutes, in: TimeAway.thresholdRange) {
                Text("After \(settings.thresholdMinutes) min without input")
                    // The form dims only the arrows of a disabled stepper, so the words dim by hand.
                    .foregroundStyle(settings.asks ? .primary : .secondary)
            }
            .accessibilityLabel("Minutes without input before it asks")
            .accessibilityValue(Text(settings.thresholdMinutes, format: .number))
            .disabled(!settings.asks)
        }
    }
}

/// Settings, General: when the working day starts and ends, in steps of a
/// quarter hour, for every workspace without hours of its own. The end never
/// comes at or before the start.
struct WorkingHoursSection: View {
    let setting: WorkingHoursSetting

    var body: some View {
        let hours = setting.hours
        // As the other sections of General: a titled group, the explanation in its last row.
        Section("Working hours") {
            LabeledContent("Starts at") {
                WorkingHoursStepper(.start, of: hours, spoken: "Working day starts at") { setting.set($0) }
            }
            LabeledContent("Ends at") {
                WorkingHoursStepper(.end, of: hours, spoken: "Working day ends at") { setting.set($0) }
            }
            Text("The same on every day, for each workspace without working hours of its own.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// When working hours start or end: the time, then the stepper's arrows, as
/// the planned block's Start, in quarter hours from 0:00 to 24:00. The end
/// never comes at or before the start. Settings, General, and a workspace's
/// own hours each show one for the start and one for the end.
struct WorkingHoursStepper: View {
    /// Which of the two times it sets.
    enum Edge {
        case start
        case end
    }

    let edge: Edge
    let hours: WorkingHours
    /// What VoiceOver reads for the stepper.
    let spoken: LocalizedStringKey
    /// Takes the hours with the new time.
    let set: (WorkingHours) -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ edge: Edge, of hours: WorkingHours, spoken: LocalizedStringKey, set: @escaping (WorkingHours) -> Void) {
        self.edge = edge
        self.hours = hours
        self.spoken = spoken
        self.set = set
    }

    var body: some View {
        let step = DayPlanner.step
        let isStart = edge == .start
        let minutes = isStart ? hours.start : hours.end
        let title: LocalizedStringKey = isStart ? "Starts at" : "Ends at"
        HStack(spacing: 6) {
            Text(verbatim: Self.clock(minutes))
                .monospacedDigit()
                // A disabled stepper dims only its arrows, as on an archived workspace, so the time dims by hand.
                .foregroundStyle(isEnabled ? .primary : .secondary)
            Stepper(
                title,
                value: Binding(get: { minutes }, set: {
                    set(isStart ? WorkingHours(start: $0, end: hours.end) : WorkingHours(start: hours.start, end: $0))
                }),
                in: isStart ? 0 ... hours.end - step : hours.start + step ... 24 * 60,
                step: step,
            )
            .labelsHidden()
            .accessibilityLabel(spoken)
            .accessibilityValue(Text(verbatim: Self.clock(minutes)))
        }
    }

    /// `minutes` after midnight as the clock shows them, such as 9:00, or
    /// "midnight" for the next one.
    private static func clock(_ minutes: Int) -> String {
        guard minutes < 24 * 60 else { return String(localized: "midnight") }
        let start = Calendar.current.startOfDay(for: .now)
        let time = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: start)
        return timeOfDay(time ?? start)
    }
}

#Preview("Sample data") {
    let container = ModelContainer.sample
    let local = ModelContainer.sampleFolders(for: container)
    SettingsView(
        container: container, localContainer: local,
        calendars: local.map {
            SampleData.calendarConnection(access: .allowed, context: $0.mainContext, calendar: .current)
        },
        hookSetup: .sample,
        terminalFocus: TerminalFocus(isSample: true), awaySettings: AwaySettings(defaults: nil),
        commandBarShortcut: .preview(.commandBar), switcherShortcut: .preview(.sessionSwitcher), alerts: nil,
        trackers: .sample, outsideCommands: .preview, proposals: ProposalSettings(defaults: nil),
        navigation: SettingsNavigation(),
    )
}

#Preview("No store") {
    SettingsView(
        container: nil, localContainer: nil, calendars: nil, hookSetup: .sample,
        terminalFocus: TerminalFocus(isSample: true),
        awaySettings: AwaySettings(defaults: nil), commandBarShortcut: nil,
        switcherShortcut: .preview(.sessionSwitcher), alerts: nil, trackers: nil, outsideCommands: .preview,
        proposals: ProposalSettings(defaults: nil), navigation: SettingsNavigation(),
    )
}
