import DontBurnCore
import Foundation
import os
import UserNotifications

/// What one of the app's notifications says, and what its actions need. It
/// carries no sound, since the app plays it, see ``AlertCenter``.
struct AlertNote {
    let title: String
    let body: String
    /// The identifier of the category that offers its actions, or empty for none.
    let category: String
    /// What its actions read, such as the session's id under ``AlertCenter/sessionKey``.
    let info: [String: String]

    init(_ text: (title: String, body: String), category: String = "", info: [String: String] = [:]) {
        title = text.title
        body = text.body
        self.category = category
        self.info = info
    }
}

/// The one way every notification of the app reaches the screen: only when
/// notifications are allowed, silently without the permission, and never
/// asking for it. A request that fails is logged with what it was for.
extension AlertCenter {
    /// Whether macOS shows the app's notifications. Read at each post, since
    /// the answer can change in System Settings at any time.
    func isAllowed() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Shows `note` at once, after the changes already asked for, when
    /// notifications are allowed. It replaces the notification shown under
    /// the same `identifier`. `failure` says in the log what could not be shown.
    func postNow(_ note: AlertNote, identifier: String, failure: String) {
        enqueue { [self] in
            guard await isAllowed() else { return }
            await add(note, identifier: identifier, failure: failure)
        }
    }

    /// Adds `note` for the second `date` lies in, or at once with `nil`. The
    /// caller asks ``isAllowed()`` first, once for a whole plan.
    func add(_ note: AlertNote, identifier: String, at date: Date? = nil, failure: String) async {
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.categoryIdentifier = note.category
        content.userInfo = note.info
        // No trigger: it shows now.
        var trigger: UNCalendarNotificationTrigger?
        if let date {
            let second = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            trigger = UNCalendarNotificationTrigger(dateMatching: second, repeats: false)
            // Its second has begun, so it was shown already, and adding it again would only take it away.
            guard trigger?.nextTriggerDate() != nil else { return }
        }
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        } catch {
            log.error("\(failure, privacy: .public): \(error.localizedDescription)")
        }
    }
}
