import os
import SwiftUI

/// Runs the changes made on a Settings page, and remembers whether the last one failed.
@MainActor
@Observable
final class SettingsChanges {
    /// Whether the last change was not saved.
    private(set) var hasFailed = false
    @ObservationIgnored private let log: Logger

    /// Changes that are logged under `category` when they fail.
    init(_ category: String) {
        log = .app(category)
    }

    /// Runs `change`, and logs it when it fails. The `action` is public in the
    /// log, since it is always a literal here. The error stays private.
    func perform(_ action: StaticString, _ change: () throws -> Void) {
        do {
            try change()
            // A field saves with each key, which must not draw the page again.
            if hasFailed {
                hasFailed = false
            }
        } catch {
            hasFailed = true
            log.error("Could not \(action.description, privacy: .public): \(error.localizedDescription)")
        }
    }
}

extension View {
    /// The Settings page, with a line under it while the last of `changes` is not saved.
    func saysWhatFailed(_ changes: SettingsChanges) -> some View {
        VStack(spacing: 0) {
            self
            if changes.hasFailed {
                let message = String(localized: "The change was not saved.")
                Divider()
                ErrorLine(message)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .onAppear { AccessibilityNotification.Announcement(message).post() }
            }
        }
    }
}

/// A sentence on what went wrong, with a warning sign, under what it is about.
struct ErrorLine: View {
    private let message: String

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .foregroundStyle(Color.bad)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
private extension SettingsChanges {
    /// Changes whose last one failed, for the preview.
    static var failed: SettingsChanges {
        let changes = SettingsChanges("preview")
        changes.perform("save a preview") { throw CancellationError() }
        return changes
    }
}

#Preview("A change that failed") {
    Text(verbatim: "Acme")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .saysWhatFailed(.failed)
        .frame(width: 760, height: 470)
}
#endif
