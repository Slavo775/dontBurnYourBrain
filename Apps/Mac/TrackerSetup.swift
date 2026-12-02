import DontBurnCore
import Foundation
import os
import SwiftData
import SwiftUI

/// What Settings needs to reach the issue trackers: where their secrets are
/// kept, Trello's API address, and with the sample data, the sample
/// accounts' trackers.
///
/// A secret is read only when the user acts in the tracker settings: Test,
/// or a project's place row, such as Board, and always off the main actor.
@MainActor
struct TrackerSetup {
    /// Where the accounts' secrets are kept.
    let secrets: any SecretStoring
    /// The address a new Trello account reaches Trello at.
    let trelloAddress: String
    /// The sample accounts' trackers, by Keychain item name, or none.
    let samples: [String: any IssueTracking]

    /// The setup of this launch. With the sample data, secrets stay in memory
    /// and the sample accounts are served with no network. Otherwise they go
    /// to the Keychain, under a service named after the bundle identifier.
    /// Only the Dev build takes `standIn`, from `-DontBurnTrelloAddress`, a
    /// plain `http` address on this Mac for new Trello accounts.
    static func current(sampleData: Bool, standIn: String?) -> TrackerSetup {
        let secrets: any SecretStoring = if !sampleData, let bundleIdentifier = Bundle.main.bundleIdentifier {
            KeychainSecrets(service: "\(bundleIdentifier).trackers")
        } else {
            // Without a bundle identifier there is no service of the app's
            // own, so, as with the sample data, nothing outlives the launch.
            InMemorySecrets()
        }
        let standInAddress = BuildInfo.isDevBuild ? standIn.flatMap(TrelloStandIn.address(from:)) : nil
        return TrackerSetup(
            secrets: secrets,
            trelloAddress: standInAddress ?? TrelloTracker.defaultAddress,
            samples: sampleData ? SampleData.trackers : [:],
        )
    }

    /// The sample setup, for previews.
    static let sample = TrackerSetup(
        secrets: InMemorySecrets(), trelloAddress: TrelloTracker.defaultAddress, samples: SampleData.trackers,
    )

    /// The adapter of `account`, on the place `scope` or on none.
    func tracker(for account: TrackerAccount, scope: String? = nil) async throws -> any IssueTracking {
        try await account.connection.tracker(scope: scope, secrets: secrets, samples: samples)
    }

    /// Adds a Trello account for `credentials` to `context` once Trello
    /// accepts them, named after the user, with its secret in one item.
    /// Cancelled before the account is saved, it leaves nothing behind.
    func addTrello(_ credentials: TrelloCredentials, to context: ModelContext) async throws {
        let name = try await TrelloTracker(address: trelloAddress, credentials: credentials).accountName()
        let account = TrackerAccount(kind: .trello, baseAddress: trelloAddress, displayName: name)
        try await secrets.saveOffMainActor(credentials.secret, for: account.keychainItemID)
        context.insert(account)
        do {
            // Here, after the last wait, so a cancel that came during the
            // Keychain save is undone too.
            try Task.checkCancellation()
            try context.save()
        } catch {
            context.delete(account)
            do {
                try await secrets.removeSecretOffMainActor(for: account.keychainItemID)
            } catch {
                log.error("Could not remove the secret of an account that was not saved: \(error)")
            }
            throw error
        }
    }

    /// Removes `account`'s secret, then the account itself, which also
    /// clears it and its place from its projects. A refusal from the
    /// Keychain leaves the account as it was.
    func remove(_ account: TrackerAccount, from context: ModelContext) async throws {
        try await secrets.removeSecretOffMainActor(for: account.keychainItemID)
        try account.delete(from: context)
    }

    private var log: Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "trackers")
    }
}

/// What the user reads about `error` from a tracker of `kind`.
func trackerMessage(_ error: any Error, kind: TrackerKind) -> Text {
    let name = kind.name
    switch error {
    case IssueTrackerError.unauthorized: return Text("\(name) refused the key or the token.")
    case IssueTrackerError.unreachable: return Text("\(name) can't be reached. Check the connection and try again.")
    case IssueTrackerError.rateLimited: return Text("\(name) asks to slow down. Try again in a minute.")
    case IssueTrackerError.missingSecret: return Text("The token could not be read from the Keychain.")
    case IssueTrackerError.unavailable: return Text("The app can't reach this tracker.")
    case IssueTrackerError.unexpectedResponse: return Text("\(name) answered in a way the app doesn't understand.")
    case is SecretStoreError: return Text("The Keychain refused, so nothing changed.")
    default: return Text("Something went wrong. Try again.")
    }
}
