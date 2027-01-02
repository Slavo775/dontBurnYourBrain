import DontBurnCore
import SwiftUI

/// The row's state in its tracker under its number, after a dot of its
/// color: amber while something waits for him, green once it is in the
/// tracker, red when it failed, and muted when nothing goes or what is left
/// to do goes by itself.
struct ReviewState: View {
    let state: WorklogState
    /// Whether what is left to do is the app's, see ``DontBurnCore/TimeReview/Row/isLeftToApp``.
    let isLeftToApp: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(label)
        }
        .font(.system(size: 12))
        .foregroundStyle(color)
    }

    /// Whether something is left to do, and the app does it.
    private var goesByItself: Bool {
        switch state {
        case .toSend, .changed, .toRemove: isLeftToApp
        default: false
        }
    }

    private var label: String {
        guard !goesByItself else { return String(localized: "goes by itself") }
        return switch state {
        case .toSend: String(localized: "to send")
        case .leftOut, .noIssue: String(localized: "left out")
        case .nothingToSend: String(localized: "nothing to send")
        case .otherAccount: String(localized: "not sent")
        case .sent: String(localized: "in the tracker")
        // Short enough for one line in the 170 pt column, as the prototype's "changed, Jira has 3:15".
        case let .changed(seconds):
            String(localized: "changed, tracker has \(MenuBarLabel.hoursAndMinutes(TimeInterval(seconds)))")
        case .toRemove: String(localized: "to remove")
        case .failed(.changedThere): String(localized: "changed in the tracker")
        case .failed: String(localized: "failed")
        case .accountGone: String(localized: "account gone")
        case let .forwarded(forward): forward.label
        }
    }

    private var color: Color {
        switch state {
        case .toSend, .changed, .toRemove: goesByItself ? .muted : .warn
        case .failed(.changedThere): .warn
        case .sent: .good
        case .failed, .otherAccount: .bad
        case .leftOut, .noIssue, .nothingToSend, .accountGone, .forwarded: .muted
        }
    }
}
