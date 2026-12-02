import Foundation
import SwiftData

/// Why a tracker account could not be added or used.
public enum TrackerAccountError: Error, Equatable, Sendable {
    /// The site address is not one the app talks to. See ``JiraSite/address(from:)``.
    case invalidSiteAddress
    /// The email is blank, too long, or holds spaces or no `@`.
    case invalidEmail
    /// The token is blank, too long, or holds spaces.
    case invalidToken
    /// The account's sign-in is not in the Keychain, or cannot be read.
    case signInMissing
    /// The app has no adapter for the account's kind of tracker yet.
    case kindNotSupported
}

/// Adds and removes tracker accounts, with their sign-in in the Keychain,
/// and gives each account's adapter.
///
/// An account and its Keychain item come and go together: a failed add
/// leaves neither, and removing an account removes its item first.
public struct TrackerAccountRoster {
    /// The longest email or token that is kept.
    static let maximumLength = 1024

    private let context: ModelContext
    private let secrets: any SecretStoring

    /// The accounts in `context`, with their sign-ins in `secrets`.
    public init(context: ModelContext, secrets: any SecretStoring) {
        self.context = context
        self.secrets = secrets
    }

    /// The site's root and the sign-in for a Jira account, from what the user
    /// typed, with the email and the token trimmed. Throws what is wrong
    /// first: the address, then the email, then the token.
    public static func jiraSignIn(
        siteAddress: String, email: String, token: String,
    ) throws(TrackerAccountError) -> (site: URL, signIn: JiraSignIn) {
        guard let site = JiraSite.address(from: siteAddress) else { throw .invalidSiteAddress }
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlain(email), email.contains("@") else { throw .invalidEmail }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlain(token) else { throw .invalidToken }
        return (site, JiraSignIn(email: email, token: token))
    }

    /// Adds a Jira account for the site at `siteAddress`, named `displayName`,
    /// or after the site's host when that is blank, with `email` and `token`
    /// kept in its Keychain item.
    ///
    /// Checks the input as ``jiraSignIn(siteAddress:email:token:)`` does,
    /// keeps the sign-in, then saves the account. When either fails, nothing
    /// of the account is left.
    @discardableResult
    public func addJira(
        siteAddress: String, email: String, token: String, displayName: String,
    ) throws -> TrackerAccount {
        let (site, signIn) = try Self.jiraSignIn(siteAddress: siteAddress, email: email, token: token)
        // JSON of two strings is always UTF-8, so this never fails.
        guard let kept = try String(bytes: JSONEncoder().encode(signIn), encoding: .utf8) else {
            throw TrackerAccountError.invalidToken
        }
        let name = displayName.isBlank ? site.host() ?? "" : displayName
        let account = TrackerAccount(kind: .jira, baseAddress: site.absoluteString, displayName: name)
        try secrets.save(kept, for: account.keychainItemID)
        context.insert(account)
        do {
            try context.save()
        } catch {
            context.delete(account)
            // The save's error is the one to report. An item left behind
            // belongs to no account, so nothing ever reads it.
            try? secrets.removeSecret(for: account.keychainItemID)
            throw error
        }
        return account
    }

    /// Removes `account`: its Keychain item first, then the account. Its
    /// projects lose it and their scope, and its issue links lose it.
    ///
    /// When the item cannot be removed, the account and its projects stay as
    /// they were, so it can be removed again.
    public func remove(_ account: TrackerAccount) throws {
        try secrets.removeSecret(for: account.keychainItemID)
        // The delete rule clears only the account, and a scope without it means nothing.
        for project in account.projects ?? [] {
            project.useTracker(nil)
        }
        context.delete(account)
        try context.save()
    }

    /// The sign-in kept for the Jira `account`. Throws
    /// ``TrackerAccountError/signInMissing`` when there is none or it cannot be read.
    public func jiraSignIn(for account: TrackerAccount) throws -> JiraSignIn {
        // An item that does not decode is as good as none: the account has to be added again.
        guard let kept = try secrets.secret(for: account.keychainItemID),
              let signIn = try? JSONDecoder().decode(JiraSignIn.self, from: Data(kept.utf8))
        else { throw TrackerAccountError.signInMissing }
        return signIn
    }

    /// The adapter for `account`, with listing and search in `scope`, or
    /// anywhere with `nil`, sending its requests through `transport` and
    /// waiting on `clock`.
    ///
    /// Reads the account's sign-in. Throws when its address or its sign-in
    /// is not usable, or when the app has no adapter for its kind yet.
    public func tracker(
        for account: TrackerAccount, scope: String?, transport: any HTTPFetching, clock: any Clock<Duration>,
    ) throws -> any IssueTracking {
        switch account.kind {
        case .jira:
            guard let site = JiraSite.address(from: account.baseAddress) else {
                throw TrackerAccountError.invalidSiteAddress
            }
            return try JiraTracker(
                site: site, signIn: jiraSignIn(for: account), scope: scope, transport: transport, clock: clock,
            )
        case .trello:
            throw TrackerAccountError.kindNotSupported
        }
    }

    /// Whether `text` is 1 to ``maximumLength`` bytes with no whitespace or control character.
    private static func isPlain(_ text: String) -> Bool {
        (1 ... maximumLength).contains(text.utf8.count) && !text.holdsSpaceOrControl
    }
}

public extension Project {
    /// Takes `account` as the project's tracker, or none with `nil`. Another
    /// account clears the scope, which named a place in the one before.
    func useTracker(_ account: TrackerAccount?) {
        guard account?.id != trackerAccount?.id else { return }
        trackerAccount = account
        trackerScope = nil
    }
}
