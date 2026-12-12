import AppKit
import DontBurnCore
import UserNotifications

/// The notifications of planned blocks that are due: one per block, planned
/// ahead and replaced on every change of the plan, as the timer's are, with
/// a Start that starts the block and a Skip that skips it. While a block is
/// still due with nothing running, it is shown again every 10 minutes under
/// the same identifier, which replaces the one shown. The rules are
/// ``DuePlan``'s, ``DueBlockAlert``'s and ``AutoStart``'s.
extension AlertCenter {
    /// Replaces the pending notifications of planned blocks with `plan`, the
    /// one for `now`, when it changed, as ``DueBlockAlert/isChange(from:to:at:)``
    /// says, and always the first time after a launch, even with an empty plan.
    func schedule(due plan: [DueBlockAlert], at now: Date) {
        guard wantedDue.map({ DueBlockAlert.isChange(from: $0, to: plan, at: now) }) ?? true else { return }
        wantedDue = plan
        enqueue { [self] in await replacePendingDue(with: plan) }
    }

    /// Shows `alert` again at once, as a reminder that its block is still
    /// due, under the block's own identifier, so it replaces the one shown
    /// and never stacks. It is not planned ahead: adding a request under that
    /// identifier would take the one shown off the screen. Silent, as every
    /// notification is, and only when notifications are allowed: this never
    /// asks for the permission.
    func remind(_ alert: DueBlockAlert) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(
                    identifier: Self.identifier(ofBlock: alert.block), content: Self.content(of: alert), trigger: nil,
                ))
            } catch {
                log.error("Could not remind of a planned block: \(error.localizedDescription)")
            }
        }
    }

    /// Shows at once that a notification's Start started nothing, and why in
    /// `reason`. Only when notifications are allowed, which they were for
    /// the Start to be pressed. A new one replaces the last.
    func notifyPlanNotStarted(_ reason: String) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Nothing started")
            content.body = reason
            let identifier = "\(Bundle.main.bundleIdentifier ?? "").plannedBlockNotStarted"
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            } catch {
                log.error("Could not say why a planned block did not start: \(error.localizedDescription)")
            }
        }
    }

    /// The category of a planned block's notification, which offers Start and Skip.
    static var plannedBlockCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: plannedBlockCategoryID,
            actions: [
                UNNotificationAction(identifier: startAction, title: String(localized: "Start"), options: []),
                UNNotificationAction(identifier: skipAction, title: String(localized: "Skip"), options: []),
            ],
            intentIdentifiers: [],
            options: [],
        )
    }

    /// The category of a planned break's notification, which offers Start alone.
    static var plannedBreakCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: plannedBreakCategoryID,
            actions: [UNNotificationAction(identifier: startAction, title: String(localized: "Start"), options: [])],
            intentIdentifiers: [],
            options: [],
        )
    }

    /// The Start action's identifier.
    nonisolated static let startAction = "start"
    /// The Skip action's identifier.
    nonisolated static let skipAction = "skip"
    /// The key of the planned block's id in a notification's `userInfo`.
    nonisolated static let blockKey = "block"

    private static var plannedBlockCategoryID: String {
        "\(Bundle.main.bundleIdentifier ?? "").plannedBlock"
    }

    private static var plannedBreakCategoryID: String {
        "\(Bundle.main.bundleIdentifier ?? "").plannedBreak"
    }

    /// What the notification of `alert` shows and carries: its text, its
    /// actions, and the planned item's id for them.
    private static func content(of alert: DueBlockAlert) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        (content.title, content.body) = alert.text
        content.categoryIdentifier = alert.isBreak ? plannedBreakCategoryID : plannedBlockCategoryID
        content.userInfo = [blockKey: alert.block.uuidString]
        return content
    }

    /// The identifier of the notification of the planned block `id`, named
    /// after the bundle identifier. A UUID's text is plain, so it is safe.
    static func identifier(ofBlock id: UUID) -> String {
        "\(AlertKind.plannedBlockDue.identifier).\(id.uuidString)"
    }

    /// Replaces the pending notifications of planned blocks with `plan`, but
    /// leaves those that may be on their way to the screen, as
    /// ``DueBlockAlert/replacing(_:with:at:)`` says. Every other request of a
    /// planned block is removed, also one an earlier launch left, so a block
    /// removed or moved never announces its old time.
    func replacePendingDue(with plan: [DueBlockAlert]) async {
        // The clock is read as the removal runs, which an earlier change in the queue can make later than the tick.
        let spared: Set<UUID>
        (pendingDue, spared) = DueBlockAlert.replacing(pendingDue, with: plan, at: .now)
        let kept = Set(spared.map(Self.identifier(ofBlock:)))
        let prefix = "\(AlertKind.plannedBlockDue.identifier)."
        let stale = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(prefix) && !kept.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        for alert in plan {
            let content = Self.content(of: alert)
            let moment = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: alert.date,
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)
            // Its second has begun, so it was shown already, and adding it again would only take it away.
            guard trigger.nextTriggerDate() != nil else { continue }
            do {
                try await center.add(UNNotificationRequest(
                    identifier: Self.identifier(ofBlock: alert.block), content: content, trigger: trigger,
                ))
            } catch {
                log.error("Could not schedule a planned block's notification: \(error.localizedDescription)")
            }
        }
    }
}

private extension DueBlockAlert {
    /// The title and the body: "Acme block is due", or "Break is due" for a
    /// planned break, and "Planned 10:30 to 12:00." Never an issue's title,
    /// a meeting's or a break's name.
    var text: (String, String) {
        let from = planned.start.formatted(date: .omitted, time: .shortened)
        let until = planned.end.formatted(date: .omitted, time: .shortened)
        let title = if isBreak {
            String(localized: "Break is due")
        } else if workspace.isBlank {
            String(localized: "Planned block is due")
        } else {
            String(localized: "\(workspace) block is due")
        }
        return (title, String(localized: "Planned \(from) to \(until)."))
    }
}

/// Shows a notification as a banner even while the app is in front, and
/// hands a session notification's Focus, a planned block's Start and Skip
/// and the Undo of a start by the plan on.
final class ForegroundPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private let focus: @MainActor @Sendable (AgentSession.ID) -> Void
    private let start: @MainActor @Sendable (UUID) -> Void
    private let skip: @MainActor @Sendable (UUID) -> Void
    private let undo: @MainActor @Sendable (UUID) -> Void

    init(
        focus: @escaping @MainActor @Sendable (AgentSession.ID) -> Void,
        start: @escaping @MainActor @Sendable (UUID) -> Void,
        skip: @escaping @MainActor @Sendable (UUID) -> Void,
        undo: @escaping @MainActor @Sendable (UUID) -> Void,
    ) {
        self.focus = focus
        self.start = start
        self.skip = skip
        self.undo = undo
    }

    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        switch response.actionIdentifier {
        case AlertCenter.focusAction:
            guard let id = info[AlertCenter.sessionKey] as? String, AgentSession.isPlainID(id) else { return }
            await focus(id)
        case AlertCenter.startAction:
            guard let id = Self.block(in: info) else { return }
            await start(id)
        case AlertCenter.skipAction:
            guard let id = Self.block(in: info) else { return }
            await skip(id)
        case AlertCenter.undoAction:
            guard let id = Self.block(in: info) else { return }
            await undo(id)
        default:
            return
        }
    }

    /// The planned block's id a notification carries, or `nil`. A UUID's
    /// text is 36 characters, so nothing longer is read.
    private static func block(in info: [AnyHashable: Any]) -> UUID? {
        guard let text = info[AlertCenter.blockKey] as? String, text.utf8.count == 36 else { return nil }
        return UUID(uuidString: text)
    }

    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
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
