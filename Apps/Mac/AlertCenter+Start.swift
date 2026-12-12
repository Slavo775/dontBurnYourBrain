import AppKit
import DontBurnCore
import UserNotifications

/// What the notification of a start by the plan says: what started, until
/// when, and what ran out into it. Never an issue's title, a meeting's or a note.
struct PlanStartNotice: Equatable {
    /// A planned item as the text names it.
    enum Item: Equatable {
        /// A block, by its workspace's name as typed.
        case block(String)
        /// A break, never by its name.
        case plannedBreak
    }

    /// What started.
    let started: Item
    /// When it ends, with no pause.
    let until: Date
    /// What ran out right into the start, or `nil`.
    let ended: Item?
    /// The planned item's identifier, which Undo carries.
    let item: UUID
    /// Whether the notification offers Undo, for a block alone.
    let canUndo: Bool

    /// The title and the body, such as "Acme ended. Globex started, until
    /// 14:00" and "Your plan started it. Undo works for 5 minutes."
    var text: (String, String) {
        let until = until.formatted(date: .omitted, time: .shortened)
        // A workspace may have an empty or blank name, and the text then names none.
        let started = switch started {
        case let .block(name) where !name.isBlank: String(localized: "\(name) started, until \(until)")
        case .block: String(localized: "Planned block started, until \(until)")
        case .plannedBreak: String(localized: "Break started, until \(until)")
        }
        let body = canUndo
            ? String(localized: "Your plan started it. Undo works for 5 minutes.")
            : String(localized: "Your plan started it.")
        guard let ended else { return (started, body) }
        let endedText = switch ended {
        case let .block(name) where !name.isBlank: String(localized: "\(name) ended.")
        case .block: String(localized: "Block ended.")
        case .plannedBreak: String(localized: "Break ended.")
        }
        let title = String(
            localized: "\(endedText) \(started)",
            comment: "A notification's title: what ran out, then what the plan started right after it.",
        )
        return (title, body)
    }
}

/// The notifications of the plan's own starts: one per start, which says what
/// started and offers Undo for a block, and the end that a planned item might
/// have started at, shown at its moment when nothing started there. None of
/// them ever asks for the permission. The start's shows only while the switch
/// of "When a planned block or break is due" is on. While it is off, an end's
/// notification is planned ahead as before, and shows by its own switch.
extension AlertCenter {
    /// Shows at once what the plan started, as `notice` says, replacing the
    /// last such notification. The started item's notification that it is
    /// due goes, and after a run-out the notification of that end too, so
    /// only the start's stays. While the start's is off, the end's stays.
    func notifyPlanStart(_ notice: PlanStartNotice) {
        let shows = settings.notifications.contains(.plannedBlockDue)
        var gone = [Self.identifier(ofBlock: notice.item)]
        switch shows ? notice.ended : nil {
        case .block: gone.append(AlertKind.blockEnd.identifier)
        case .plannedBreak: gone.append(AlertKind.breakEnd.identifier)
        case nil: break
        }
        enqueue { [self, gone] in
            center.removeDeliveredNotifications(withIdentifiers: gone)
            guard shows else { return }
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            (content.title, content.body) = notice.text
            if notice.canUndo {
                content.categoryIdentifier = Self.planStartCategoryID
                content.userInfo = [Self.blockKey: notice.item.uuidString]
            }
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(
                    identifier: Self.planStartIdentifier, content: content, trigger: nil,
                ))
            } catch {
                log.error("Could not say what the plan started: \(error.localizedDescription)")
            }
        }
    }

    /// Takes the notification of the last start by the plan off the screen, once it was undone.
    func withdrawPlanStart() {
        enqueue { [self] in center.removeDeliveredNotifications(withIdentifiers: [Self.planStartIdentifier]) }
    }

    /// Shows at once that a notification's Undo undid nothing, and why in
    /// `reason`. Only when notifications are allowed, which they were for
    /// the Undo to be pressed. A new one replaces the last.
    func notifyNothingUndone(_ reason: String) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Nothing undone")
            content.body = reason
            let identifier = "\(Bundle.main.bundleIdentifier ?? "").planStartNotUndone"
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            } catch {
                log.error("Could not say why a start was not undone: \(error.localizedDescription)")
            }
        }
    }

    /// Shows `alert` at once, an end that was not planned ahead because a
    /// planned item might have started there, when nothing started. It
    /// replaces any notification of its kind, as a planned one does.
    func notifyNow(_ alert: PlannedAlert) {
        enqueue { [self] in
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            (content.title, content.body) = alert.text
            do {
                // No trigger: it shows now.
                try await center.add(UNNotificationRequest(
                    identifier: alert.kind.identifier, content: content, trigger: nil,
                ))
            } catch {
                log.error("Could not show a notification: \(error.localizedDescription)")
            }
        }
    }

    /// The category of a block's start by the plan, which offers Undo.
    static var planStartCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: planStartCategoryID,
            // No option: Undo puts the block back, and brings no app forward.
            actions: [UNNotificationAction(identifier: undoAction, title: String(localized: "Undo"), options: [])],
            intentIdentifiers: [],
            options: [],
        )
    }

    /// The Undo action's identifier.
    nonisolated static let undoAction = "undo"

    private static var planStartCategoryID: String {
        "\(Bundle.main.bundleIdentifier ?? "").planStart"
    }

    /// The identifier of the notification of a start by the plan, the same
    /// each time, so a new one replaces the last.
    private static var planStartIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "").planStarted"
    }
}
