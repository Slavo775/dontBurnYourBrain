import DontBurnCore
import Foundation
import SwiftData

/// The trackers the session column looks its sessions' issues up in: one per
/// account and scope, made once for the app's run, so an account's sign-in
/// is read from the Keychain again only when the owner acts.
///
/// Each read may ask the owner for his login password, as the Keychain does
/// after every update of an app signed for this Mac alone. So a tracker is
/// kept while the column hides and shows, working or not. One that could not
/// be made, as when the read was denied, marks its account, and no lookup
/// makes one again for it, in any scope. Only the owner makes one again: by
/// opening a session's picker, whose tracker the lookups then use when it
/// works, by giving the project another account or adding one in Settings,
/// which is new here, or by starting the app again.
@MainActor
final class SessionTrackers {
    private struct Key: Hashable {
        let account: UUID
        let scope: String?
    }

    /// Makes the tracker of an account in a scope, reading its sign-in.
    private let make: @MainActor (TrackerAccount, String?, ModelContext) -> IssuePicker.Tracker
    /// The accounts' store, which `make` reads with.
    private let context: ModelContext
    private var working: [Key: any IssueTracking] = [:]
    /// The accounts whose tracker could not be made.
    private var failed: Set<UUID> = []

    /// The trackers `make` makes, with the accounts in `context`.
    init(
        make: @escaping @MainActor (TrackerAccount, String?, ModelContext) -> IssuePicker.Tracker,
        context: ModelContext,
    ) {
        self.make = make
        self.context = context
    }

    /// The tracker of `account` in `scope` for the picker the owner opened,
    /// made afresh. The lookups use it too when it works. When it does not,
    /// the account is marked.
    func pickerTracker(for account: TrackerAccount, scope: String?) -> IssuePicker.Tracker {
        let tracker = make(account, scope, context)
        keep(tracker.adapter, for: account, scope: scope)
        return tracker
    }

    /// The adapter to look an issue of `account` up in, in `scope`: the one
    /// kept, or one made now for an account that is not marked. `nil` when
    /// the account's tracker could not be made, now or before.
    func lookUpAdapter(for account: TrackerAccount, scope: String?) -> (any IssueTracking)? {
        if let adapter = working[Key(account: account.id, scope: scope)] {
            return adapter
        }
        guard !failed.contains(account.id) else { return nil }
        return keep(make(account, scope, context).adapter, for: account, scope: scope)
    }

    @discardableResult
    private func keep(
        _ adapter: Result<any IssueTracking, any Error>, for account: TrackerAccount, scope: String?,
    ) -> (any IssueTracking)? {
        switch adapter {
        case let .success(adapter):
            working[Key(account: account.id, scope: scope)] = adapter
            failed.remove(account.id)
            return adapter
        case .failure:
            failed.insert(account.id)
            return nil
        }
    }
}
