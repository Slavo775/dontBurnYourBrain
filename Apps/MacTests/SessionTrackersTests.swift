import DontBurnCore
import Foundation
import Security
import Testing

/// Makes trackers for the accounts named in `failing` fail, as a sign-in the
/// Keychain did not give, and keeps each call as the account's name and scope.
@MainActor
private final class Makers {
    var failing: Set<String> = []
    private(set) var calls: [String] = []

    func make(_ account: TrackerAccount, _ scope: String?) -> IssuePicker.Tracker {
        calls.append("\(account.displayName) \(scope ?? "no scope")")
        return IssuePicker.Tracker(
            name: account.displayName, kind: account.kind,
            adapter: failing.contains(account.displayName)
                ? .failure(SecretStoreError.keychain(errSecAuthFailed)) : .success(LookUpTracker()),
        )
    }
}

/// When the session column's trackers are made again, by account and scope.
@MainActor
struct SessionTrackersTests {
    private let acme = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    private let personal = TrackerAccount(
        kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Personal Trello",
    )

    private func trackers(_ makers: Makers) throws -> SessionTrackers {
        let context = try ModelStore.inMemory().mainContext
        return SessionTrackers(make: { account, scope, _ in makers.make(account, scope) }, context: context)
    }

    @Test func `an account that failed does not stop another, and each working scope is made once`() throws {
        let makers = Makers()
        makers.failing = ["Acme Jira"]
        let trackers = try trackers(makers)

        for _ in 0 ..< 3 {
            #expect(trackers.lookUpAdapter(for: acme, scope: "ACM") == nil)
            #expect(trackers.lookUpAdapter(for: acme, scope: "MOB") == nil)
            #expect(trackers.lookUpAdapter(for: personal, scope: "board-1") != nil)
            #expect(trackers.lookUpAdapter(for: personal, scope: "board-2") != nil)
        }

        #expect(makers.calls == ["Acme Jira ACM", "Personal Trello board-1", "Personal Trello board-2"])
    }

    @Test func `a picker always makes the tracker, and one that works clears the account's mark for every scope`(
    ) throws {
        let makers = Makers()
        makers.failing = ["Acme Jira"]
        let trackers = try trackers(makers)
        #expect(trackers.lookUpAdapter(for: acme, scope: "ACM") == nil)

        for _ in 0 ..< 2 {
            #expect(throws: (any Error).self) { try trackers.pickerTracker(for: acme, scope: "ACM").adapter.get() }
        }
        makers.failing = []
        #expect(throws: Never.self) { try trackers.pickerTracker(for: acme, scope: "ACM").adapter.get() }
        #expect(makers.calls.count == 4)

        #expect(trackers.lookUpAdapter(for: acme, scope: "ACM") != nil)
        #expect(makers.calls.count == 4)
        #expect(trackers.lookUpAdapter(for: acme, scope: "MOB") != nil)
        #expect(makers.calls.last == "Acme Jira MOB")
        #expect(makers.calls.count == 5)
    }
}
