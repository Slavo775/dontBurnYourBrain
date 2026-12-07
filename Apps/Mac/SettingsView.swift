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
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("General", systemImage: "gearshape", value: .general) {
                GeneralPane(
                    awaySettings: awaySettings, outsideCommands: outsideCommands,
                    instruction: hookSetup.commandInstruction, alerts: alerts,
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
                SessionsPane(setup: hookSetup, terminalFocus: terminalFocus, alerts: alerts)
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
        // One fixed size for every tab, the prototype's 760 pt, so the window
        // neither jumps between launches nor between tabs.
        .frame(width: 760, height: 470)
    }
}

/// The General tab: the alerts' switches, the question about time away, the
/// Start at login switch, commands from outside, and the app's version at the bottom.
private struct GeneralPane: View {
    let awaySettings: AwaySettings
    let outsideCommands: OutsideCommands
    let instruction: OutsideCommandInstruction?
    let alerts: AlertCenter?
    @State private var isNotificationRefused = false

    var body: some View {
        Form {
            AlertSection("When a block ends", kind: .blockEnd)
            AlertSection("When a break ends", kind: .breakEnd)
            AlertSection("When a focus interval ends", kind: .focusEnd)
            AlertSection("5 minutes before a block ends", kind: .warning)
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

/// One alert's two switches: its notification and its sound.
private struct AlertSection: View {
    let title: LocalizedStringKey
    let kind: AlertKind
    @AppStorage private var notifies: Bool
    @AppStorage private var plays: Bool

    init(_ title: LocalizedStringKey, kind: AlertKind) {
        self.title = title
        self.kind = kind
        _notifies = AppStorage(wrappedValue: AlertSettings.standard.notifications.contains(kind), kind.notificationKey)
        _plays = AppStorage(wrappedValue: AlertSettings.standard.sounds.contains(kind), kind.soundKey)
    }

    var body: some View {
        Section(title) {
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

/// A button that opens the Settings window and brings it in front of other apps,
/// on the display that was clicked, also over an app in full screen.
///
/// The app has no Dock icon, so its windows open behind the active app unless
/// the app is activated and the window is ordered front by hand. When Settings
/// closes, the app the user was in right before this app became active gets
/// the front back.
struct OpenSettingsButton: View {
    /// The window's navigation, to open it on the Sessions tab, or `nil` to
    /// open it as it was left.
    var sessionsTab: SettingsNavigation?

    @Environment(\.openSettings) private var openSettings

    /// The app the user was in last before this one, while Settings is open,
    /// to hand the front back to when it closes.
    private static var appBefore: NSRunningApplication?
    /// The one task that waits for Settings to close, while it is open.
    private static var waitingForClose: Task<Void, Never>?

    var body: some View {
        Button(sessionsTab == nil ? "Settings…" : "Open Settings, Sessions") {
            sessionsTab?.tab = .sessions
            let previous = NSWorkspace.shared.frontmostApplication
                .flatMap { $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : $0 }
            openSettings()
            let window = Self.window
            // SwiftUI makes the window `.fullScreenNone`, which keeps it off
            // another app's full-screen Space: the system then moves it to
            // another display. Only an auxiliary window may join that Space, as
            // the panels do. `.moveToActiveSpace` brings it to the Space in
            // front, not back to the one it was first opened on.
            window?.collectionBehavior.remove(.fullScreenNone)
            window?.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
            if let window {
                Self.place(window)
            }
            // `activate()` alone is declined while another app is active, even
            // after a click on the menu bar item, so the app asks with the
            // active app as the source.
            if let previous {
                NSRunningApplication.current.activate(from: previous)
            } else {
                NSApplication.shared.activate()
            }
            window?.makeKeyAndOrderFront(nil)
            if let window {
                // The last opening wins: the app in front now is the one to go back to.
                if let previous {
                    Self.appBefore = previous
                }
                if Self.waitingForClose == nil {
                    Self.giveFrontBack(when: window)
                }
            }
        }
        // A link to one tab takes no key, so ⌘ and comma keep their one meaning.
        .keyboardShortcut(sessionsTab == nil ? KeyboardShortcut(",") : nil)
    }

    private static var window: NSWindow? {
        NSApplication.shared.windows.first { $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" }
    }

    /// Moves the window, at its size, into the visible frame of the display the
    /// pointer is on, which is the one that was clicked, unless it lies there
    /// already. A saved frame can be on another display, or partly off it.
    private static func place(_ window: NSWindow) {
        let pointer = NSEvent.mouseLocation
        guard let area = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame,
              !area.contains(window.frame)
        else { return }
        let size = window.frame.size
        // Centred, and when the display is too small, its top left corner stays on it.
        window.setFrameOrigin(NSPoint(
            x: max(area.minX, min(area.midX - size.width / 2, area.maxX - size.width)),
            y: min(area.maxY - size.height, max(area.minY, area.midY - size.height / 2)),
        ))
    }

    /// Keeps `appBefore` up to date while `window` is open, and when it closes,
    /// hands the front back to that app if this app still has the front and
    /// no other window of it is open to work in.
    ///
    /// The user can leave for another app and come back, by choosing Settings
    /// again or by clicking its window, so the app before is the one that was
    /// active last before this one, not the one in front at the first opening.
    private static func giveFrontBack(when window: NSWindow) {
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        // Tasks of their own, because they wait for the window to close, long
        // after the button's action has returned.
        waitingForClose = Task {
            let activations = Task {
                for await notification in NSWorkspace.shared.notificationCenter.notifications(
                    named: NSWorkspace.didActivateApplicationNotification,
                ) {
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    // Both tasks run on the main actor, so once the window has
                    // closed, a late activation no longer changes the app before.
                    guard !Task.isCancelled, let app, app.processIdentifier != ownProcess else { continue }
                    appBefore = app
                }
            }
            for await _ in NotificationCenter.default.notifications(
                named: NSWindow.willCloseNotification, object: window,
            ) {
                break
            }
            activations.cancel()
            // Another window the user works in, such as the main window, keeps
            // the front. Panels never become main, and the menu bar item's
            // window has no title bar, so neither counts.
            let otherWindowOpen = NSApplication.shared.windows.contains {
                $0 !== window && $0.isVisible && $0.canBecomeMain
            }
            if NSApplication.shared.isActive, !otherWindowOpen {
                appBefore?.activate(from: .current)
            }
            appBefore = nil
            waitingForClose = nil
        }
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
        trackers: .sample, outsideCommands: .preview, navigation: SettingsNavigation(),
    )
}

#Preview("No store") {
    SettingsView(
        container: nil, localContainer: nil, calendars: nil, hookSetup: .sample,
        terminalFocus: TerminalFocus(isSample: true),
        awaySettings: AwaySettings(defaults: nil), commandBarShortcut: nil,
        switcherShortcut: .preview(.sessionSwitcher), alerts: nil, trackers: nil, outsideCommands: .preview,
        navigation: SettingsNavigation(),
    )
}
