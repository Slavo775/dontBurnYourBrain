import Foundation
import SwiftData

/// What making a tracker account's adapter needs, as plain values, so the
/// adapter is made off the main actor.
public struct TrackerConnection: Hashable, Sendable {
    /// The kind of tracker.
    public let kind: TrackerKind
    /// The tracker's address, as the account keeps it.
    public let address: String
    /// The reference the account's secret is kept under.
    public let secretReference: String

    /// A connection to the `kind` tracker at `address`, whose secret is kept
    /// under `secretReference`.
    public init(kind: TrackerKind, address: String, secretReference: String) {
        self.kind = kind
        self.address = address
        self.secretReference = secretReference
    }

    /// The account's adapter, on the place `scope`, such as a board id, or on
    /// none when it is `nil`.
    ///
    /// A tracker that `samples` holds under the secret reference is returned
    /// as it is, with no secret and no network, as the sample data's accounts
    /// are. Otherwise the secret is read from `secrets`, off the main actor,
    /// so a Keychain prompt never freezes the interface. This is the one place
    /// that tells the kinds of tracker apart.
    @concurrent
    public func tracker(
        scope: String?, secrets: any SecretStoring, samples: [String: any IssueTracking] = [:],
        transport: @escaping TrackerTransport = urlSessionTransport,
    ) async throws -> any IssueTracking {
        if let sample = samples[secretReference] {
            return sample
        }
        let secret: String?
        do {
            secret = try secrets.secret(for: secretReference)
        } catch {
            throw IssueTrackerError.missingSecret
        }
        guard let secret else { throw IssueTrackerError.missingSecret }
        switch kind {
        case .trello:
            guard let credentials = TrelloCredentials(secret: secret) else { throw IssueTrackerError.missingSecret }
            return try TrelloTracker(address: address, credentials: credentials, board: scope, transport: transport)
        case .jira:
            throw IssueTrackerError.unavailable
        }
    }
}

public extension TrackerAccount {
    /// What making this account's adapter needs.
    var connection: TrackerConnection {
        TrackerConnection(kind: kind, address: baseAddress, secretReference: keychainItemID)
    }

    /// Clears this account, and the place it gave, from its projects, then
    /// deletes it from `context` and saves.
    ///
    /// The caller removes the account's secret first, so a refusal from the
    /// Keychain leaves the account as it was.
    func delete(from context: ModelContext) throws {
        for project in projects ?? [] {
            project.trackerAccount = nil
            project.trackerScope = nil
        }
        context.delete(self)
        try context.save()
    }
}

public extension Project {
    /// Takes the project's issues from `account`, or from none when it is
    /// `nil`. Another account, or none, drops the place the former one gave,
    /// since a place belongs to its account.
    func useTracker(_ account: TrackerAccount?) {
        guard account?.id != trackerAccount?.id else { return }
        trackerAccount = account
        trackerScope = nil
    }
}
