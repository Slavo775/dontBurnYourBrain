import AppKit
import DontBurnCore
import os
import UserNotifications

/// Plays the alert sounds, keeps the app's pending notifications in step with
/// the timer, and shows the agent sessions' notifications.
///
/// The notifications carry no sound. The app plays it, so nothing plays
/// twice, and the sound still plays when notifications are not allowed.
/// Without the permission, scheduling is skipped silently and the timer and
/// the sounds work as before.
@MainActor
@Observable
final class AlertCenter {
    /// Whether the permission prompt is waiting for an answer. The panel and
    /// Settings, Sessions then say why it was asked.
    private(set) var isAskingPermission = false
    /// Whether macOS has not asked yet to allow notifications, so installing
    /// the hook would ask. Settings, Sessions then says why.
    private(set) var canAskPermission = false

    /// Called with a session's id when its notification's Focus is pressed.
    @ObservationIgnored var onFocus: ((AgentSession.ID) -> Void)?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    /// The notification center's delegate, which it does not keep itself.
    @ObservationIgnored private var presenter: ForegroundPresenter?
    /// The plan last asked for, which the next one is compared to.
    @ObservationIgnored private var wanted: [PlannedAlert] = []
    /// The plan last handed to the notification center, with the alerts on their way that it spared.
    /// Only the changes in the queue read and write it.
    @ObservationIgnored private var pending: [PlannedAlert] = []
    /// Each change waits for the one before, so a removal never overtakes an earlier add.
    @ObservationIgnored private var lastChange: Task<Void, Never>?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "alerts")

    init() {
        UserDefaults.standard.register(defaults: AlertKind.defaults)
        let presenter = ForegroundPresenter { [weak self] id in self?.onFocus?(id) }
        self.presenter = presenter
        // Without a delegate, a notification due while the app is in front, such as with Settings open, is dropped.
        center.delegate = presenter
        // No option: Focus brings the session's terminal forward, not this app.
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Self.focusCategory,
            actions: [
                UNNotificationAction(
                    identifier: Self.focusAction, title: String(localized: .focusSession), options: [],
                ),
            ],
            intentIdentifiers: [],
            options: [],
        )])
        // A question about time away does not outlive the app, so neither does its
        // notification: removed on quit, and again at launch after a crash. On quit
        // at once, not through `enqueue`, since the app exits before a task runs.
        center.removeDeliveredNotifications(withIdentifiers: [Self.awayIdentifier])
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.center.removeDeliveredNotifications(withIdentifiers: [Self.awayIdentifier])
            }
        }
        // Only read: the launch never asks.
        enqueue { [self] in
            canAskPermission = await center.notificationSettings().authorizationStatus == .notDetermined
        }
    }

    /// The switches from Settings, General.
    var settings: AlertSettings {
        let defaults = UserDefaults.standard
        return AlertSettings(
            notifications: Set(AlertKind.allCases.filter { defaults.bool(forKey: $0.notificationKey) }),
            sounds: Set(AlertKind.allCases.filter { defaults.bool(forKey: $0.soundKey) }),
        )
    }

    /// Plays the sound of `kind`, when its switch is on.
    func play(_ kind: AlertKind) {
        guard settings.sounds.contains(kind) else { return }
        NSSound(named: kind.soundName)?.play()
    }

    /// Asks for the permission to notify, only while it was never answered.
    func askPermissionIfUndetermined() {
        enqueue { [self] in
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            isAskingPermission = true
            do {
                let allowed = try await center.requestAuthorization(options: [.alert])
                log.info("Notifications allowed: \(allowed)")
            } catch {
                log.error("Could not ask to notify: \(error.localizedDescription)")
            }
            canAskPermission = await center.notificationSettings().authorizationStatus == .notDetermined
            isAskingPermission = false
            await replacePending(with: wanted)
        }
    }

    /// Replaces the app's pending notifications with `plan`, the one for `now`,
    /// when it changed, as ``PlannedAlert/isChange(from:to:at:)`` says.
    ///
    /// ponytail: a permission given later in System Settings takes effect at
    /// the next change of the plan, such as the next start or pause.
    func schedule(_ plan: [PlannedAlert], at now: Date) {
        guard PlannedAlert.isChange(from: wanted, to: plan, at: now) else { return }
        wanted = plan
        enqueue { [self] in await replacePending(with: plan) }
    }

    /// Shows at once that he was away for `minutes` and that the panel asks
    /// what it was, replacing the last such notification. Only when
    /// notifications are allowed: this never asks for the permission.
    func notifyAway(minutes: Int) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Away for \(blockLength(minutes))")
            content.body = String(localized: "Was it work? The answer waits in the panel.")
            do {
                // No trigger: it shows now.
                try await center.add(
                    UNNotificationRequest(identifier: Self.awayIdentifier, content: content, trigger: nil),
                )
            } catch {
                log.error("Could not show the question about time away: \(error.localizedDescription)")
            }
        }
    }

    /// Shows at once what a command from outside the app did, titled `title`.
    /// It has no switch of its own: commands from outside are on whenever one
    /// comes. Only when notifications are allowed: this never asks for the
    /// permission, which switching the commands on in Settings does.
    func notifyCommand(_ title: String) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = String(localized: "A command from outside the app did this.")
            // An identifier of its own, so each command's notification stays in the list.
            let identifier = "\(Bundle.main.bundleIdentifier ?? "").command.\(UUID().uuidString)"
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            } catch {
                log.error("Could not show what a command did: \(error.localizedDescription)")
            }
        }
    }

    /// Takes the notification about time away off the screen, once its question is answered or dropped.
    func withdrawAway() {
        enqueue { [self] in
            center.removePendingNotificationRequests(withIdentifiers: [Self.awayIdentifier])
            center.removeDeliveredNotifications(withIdentifiers: [Self.awayIdentifier])
        }
    }

    /// The identifier of the notification about time away, the same each time, so a new one replaces the old.
    private static var awayIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "").away"
    }

    /// Shows at once that the session in `row` started waiting, for
    /// ``AlertKind/sessionWaiting``, or finished, for
    /// ``AlertKind/sessionFinished``, when that switch is on, with a Focus
    /// action when the row has Focus.
    ///
    /// It shows only when notifications are allowed, and never asks for the
    /// permission: installing the hook does, with its reason beside it.
    /// A session whose id is not plain gets none. It names the project or the
    /// folder and the profile and terminal, as the row does, and never a
    /// prompt, a command, a file or a path.
    func notify(_ kind: AlertKind, about row: SessionList.Row) {
        guard settings.notifications.contains(kind), let identifier = Self.identifier(of: kind, session: row.id)
        else { return }
        let title = kind == .sessionWaiting
            ? String(localized: "\(row.name) needs you")
            : String(localized: "\(row.name) finished")
        let body = row.source
        let id = row.id
        let category = row.canFocus ? Self.focusCategory : ""
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.userInfo = [Self.sessionKey: id]
            content.categoryIdentifier = category
            do {
                // No trigger: it shows now. The same id replaces the session's last one.
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            } catch {
                log.error("Could not show a session's notification: \(error.localizedDescription)")
            }
        }
    }

    /// Takes the waiting notifications of the sessions `ids` off the screen, once they wait no longer.
    func withdrawWaiting(_ ids: [AgentSession.ID]) {
        let identifiers = ids.compactMap { Self.identifier(of: .sessionWaiting, session: $0) }
        guard !identifiers.isEmpty else { return }
        enqueue { [self] in center.removeDeliveredNotifications(withIdentifiers: identifiers) }
    }

    /// The identifier of the `kind` notification of the session `id`, named
    /// after the bundle identifier, or `nil` for an id that is not plain.
    private static func identifier(of kind: AlertKind, session id: AgentSession.ID) -> String? {
        AgentSession.isPlainID(id) ? "\(kind.identifier).\(id)" : nil
    }

    /// The category of a session's notification that offers Focus.
    private static var focusCategory: String {
        "\(Bundle.main.bundleIdentifier ?? "").session"
    }

    /// The Focus action's identifier.
    fileprivate nonisolated static let focusAction = "focus"
    /// The key of the session's id in a notification's `userInfo`.
    fileprivate nonisolated static let sessionKey = "session"

    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        // A task, since the notification center answers asynchronously and the timer's tick does not wait.
        lastChange = Task { [lastChange] in
            await lastChange?.value
            await change()
        }
    }

    /// Replaces the pending notifications with `plan`, but leaves those that
    /// may be on their way to the screen, as ``PlannedAlert/replacing(_:with:at:)`` says.
    private func replacePending(with plan: [PlannedAlert]) async {
        // The clock is read as the removal runs, which an earlier change in the queue can make later than the tick.
        let spared: Set<AlertKind>
        (pending, spared) = PlannedAlert.replacing(pending, with: plan, at: .now)
        center.removePendingNotificationRequests(
            withIdentifiers: AlertKind.allCases.filter { !spared.contains($0) }.map(\.identifier),
        )
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        for alert in plan {
            let content = UNMutableNotificationContent()
            (content.title, content.body) = alert.text
            let moment = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: alert.date,
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
            // Its second has begun, so it was shown already, and adding it again would only take it away.
            guard trigger.nextTriggerDate() != nil else { continue }
            do {
                try await center.add(UNNotificationRequest(
                    identifier: alert.kind.identifier, content: content, trigger: trigger,
                ))
            } catch {
                log.error("Could not schedule a notification: \(error.localizedDescription)")
            }
        }
    }
}

/// Shows a notification as a banner even while the app is in front, and
/// hands a session notification's Focus on.
private final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let focus: @MainActor @Sendable (AgentSession.ID) -> Void

    init(focus: @escaping @MainActor @Sendable (AgentSession.ID) -> Void) {
        self.focus = focus
    }

    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == AlertCenter.focusAction,
              let id = response.notification.request.content.userInfo[AlertCenter.sessionKey] as? String,
              AgentSession.isPlainID(id)
        else { return }
        await focus(id)
    }

    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}

extension AlertKind {
    /// The macOS system sound each alert plays, from `/System/Library/Sounds`.
    ///
    /// They ship with macOS and are played by name, so no sound file is in
    /// this repository and none needs a license of its own. The owner chose them.
    var soundName: NSSound.Name {
        switch self {
        case .blockEnd: "Submarine"
        case .breakEnd: "Glass"
        case .focusEnd: "Ping"
        case .warning: "Purr"
        case .sessionWaiting: "Tink"
        case .sessionFinished: "Pop"
        }
    }

    /// The defaults key of the notification's switch. The app's own defaults are named after its bundle identifier.
    var notificationKey: String {
        "alert.\(rawValue).notification"
    }

    /// The defaults key of the sound's switch.
    var soundKey: String {
        "alert.\(rawValue).sound"
    }

    /// The switches' values before the user changes any, from ``AlertSettings/standard``.
    static var defaults: [String: Any] {
        let standard = AlertSettings.standard
        return allCases.reduce(into: [:]) { values, kind in
            values[kind.notificationKey] = standard.notifications.contains(kind)
            values[kind.soundKey] = standard.sounds.contains(kind)
        }
    }

    /// The pending notification's identifier, the same each time, so a new one replaces the old.
    var identifier: String {
        "\(Bundle.main.bundleIdentifier ?? "").\(rawValue)"
    }
}

private extension PlannedAlert {
    /// The title and the body.
    var text: (String, String) {
        // A workspace may have an empty or blank name, and the text then names none.
        let workspace = workspace ?? ""
        let named = !workspace.isBlank
        return switch kind {
        case .breakEnd where self.workspace == nil: (
                String(localized: "Break is over"),
                String(localized: "Start a block when you're ready."),
            )
        case .blockEnd: (
                named ? String(localized: "\(workspace) block finished") : String(localized: "Block finished"),
                String(localized: "Time to stop or start the next one."),
            )
        case .breakEnd where waitsForResume: (
                String(localized: "Break is over"),
                named
                    ? String(localized: "Press Resume to go back to \(workspace).")
                    : String(localized: "Press Resume to go back to work."),
            )
        case .breakEnd: (
                String(localized: "Break is over"),
                named ? String(localized: "Back to \(workspace).") : String(localized: "Back to work."),
            )
        case .focusEnd: (
                String(localized: "Time for a break"),
                named
                    ? String(localized: "\(breakMinutes ?? 0) min break from \(workspace).")
                    : String(localized: "\(breakMinutes ?? 0) min break."),
            )
        case .warning: (
                String(localized: "5 minutes left"),
                named
                    ? String(localized: "The \(workspace) block ends soon.")
                    : String(localized: "The block ends soon."),
            )
        // A session's alert is never planned. ``AlertCenter/notify(_:about:)`` words it.
        case .sessionWaiting, .sessionFinished: ("", "")
        }
    }
}

extension LocalizedStringResource {
    /// "Focus", which brings a session's tab or window forward: on a row, the
    /// strip and a notification. A key of its own, because Rhythm's "Focus"
    /// names the focus interval, and a translator gives each its own word.
    static var focusSession: LocalizedStringResource {
        LocalizedStringResource(
            "session.focus", defaultValue: "Focus",
            comment: "Button: brings an agent session's terminal tab or editor window to the front. A verb.",
        )
    }
}
