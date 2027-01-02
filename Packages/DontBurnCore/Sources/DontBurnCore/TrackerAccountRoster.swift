import Foundation
import SwiftData

/// Why a tracker account could not be added or used.
public enum TrackerAccountError: Error, Equatable, Sendable {
    /// The site address is not one the app talks to. See ``JiraSite/address(from:)``.
    case invalidSiteAddress
    /// The email is blank, too long, or holds spaces or no `@`.
    case invalidEmail
    /// The API key is blank, too long, or holds anything but ASCII letters and digits.
    case invalidKey
    /// The token is blank, too long, or holds spaces. A Trello token holds
    /// only ASCII letters and digits.
    case invalidToken
    /// The account's sign-in is not in the Keychain, or cannot be read.
    case signInMissing
    /// The account's address is not the site its sign-in was kept for, so the
    /// sign-in is not sent there.
    case siteMismatch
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
        return (site, JiraSignIn(email: email, token: token, site: site.absoluteString))
    }

    /// Adds a Jira account for the site at `siteAddress`, named `displayName`,
    /// or after the site's host when that is blank, with `email`, `token` and
    /// the site's root kept in its Keychain item.
    ///
    /// Checks the input as ``jiraSignIn(siteAddress:email:token:)`` does,
    /// keeps the sign-in, then saves the account. When either fails, nothing
    /// of the account is left.
    @discardableResult
    public func addJira(
        siteAddress: String, email: String, token: String, displayName: String,
    ) throws -> TrackerAccount {
        let (site, signIn) = try Self.jiraSignIn(siteAddress: siteAddress, email: email, token: token)
        let name = displayName.isBlank ? site.host() ?? "" : displayName
        let account = TrackerAccount(kind: .jira, baseAddress: site.absoluteString, displayName: name)
        return try add(account, keeping: signIn)
    }

    /// The sign-in for a Trello account, from what the user typed, with the
    /// key and the token trimmed. Throws what is wrong first: the key, then
    /// the token.
    ///
    /// Each must be 1 to 256 ASCII letters and digits, as Trello's are, so
    /// neither can break the header it is sent in.
    public static func trelloSignIn(key: String, token: String) throws(TrackerAccountError) -> TrelloSignIn {
        let length = 1 ... TrelloTracker.maximumSignInLength
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TrelloTracker.isPlainID(key, length: length) else { throw .invalidKey }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TrelloTracker.isPlainID(token, length: length) else { throw .invalidToken }
        return TrelloSignIn(key: key, token: token)
    }

    /// Adds a Trello account at `address`, Trello's API or a stand-in on this
    /// Mac, named `displayName`, or "Trello" when that is blank, with `key`
    /// and `token` kept in its Keychain item.
    ///
    /// Checks the input as ``trelloSignIn(key:token:)`` does, and the address
    /// as ``TrelloTracker`` does. In a cancelled task it adds nothing, so an
    /// Add the user left while Trello answered leaves nothing behind. It keeps
    /// the sign-in, then saves the account. When either fails, nothing of the
    /// account is left.
    @discardableResult
    public func addTrello(key: String, token: String, address: String, displayName: String) throws -> TrackerAccount {
        let signIn = try Self.trelloSignIn(key: key, token: token)
        guard let root = JiraSite.address(from: address) else { throw TrackerAccountError.invalidSiteAddress }
        try Task.checkCancellation()
        let name = displayName.isBlank ? TrackerKind.trello.name : displayName
        let account = TrackerAccount(kind: .trello, baseAddress: root.absoluteString, displayName: name)
        return try add(account, keeping: signIn)
    }

    /// Connects the tasks at `address`, see
    /// ``TasksAppTracker/address(through:)``, and returns their account,
    /// named after the app. There is at most one, and nothing of it goes to
    /// the Keychain.
    ///
    /// An account of other tasks gives way to it, as when the owner connects
    /// again on another Mac: its projects take the new one, each with its
    /// scope when that is among `scopes`, the projects there now. Its links
    /// stay with no account, because their numbers name the other tasks.
    @discardableResult
    public func connectTasksApp(at address: String, scopes: [TrackerScope]) throws -> TrackerAccount {
        guard TasksApp.folder(inAddress: address) != nil else { throw TrackerAccountError.invalidSiteAddress }
        try Task.checkCancellation()
        let before = try context.fetch(FetchDescriptor<TrackerAccount>()).filter { $0.kind == .tasksApp }
        if let same = before.first(where: { $0.baseAddress == address }) {
            return same
        }
        let account = TrackerAccount(kind: .tasksApp, baseAddress: address, displayName: TrackerKind.tasksApp.name)
        context.insert(account)
        for old in before {
            for project in old.projects ?? [] {
                let scope = project.trackerScope
                project.useTracker(account)
                project.trackerScope = scopes.contains { $0.id == scope } ? scope : nil
            }
            try TimeCopyRoster(context: context).leave(old)
            context.delete(old)
        }
        try TimeCopyRoster(context: context).takeUp(for: account)
        try context.save()
        return account
    }

    /// Keeps `signIn` in `account`'s Keychain item, then saves the account.
    /// When either fails, nothing of the account is left.
    private func add(_ account: TrackerAccount, keeping signIn: some Encodable) throws -> TrackerAccount {
        try keep(signIn, for: account)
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

    /// Keeps `signIn` in `account`'s Keychain item, in place of any kept there.
    private func keep(_ signIn: some Encodable, for account: TrackerAccount) throws {
        // JSON of strings is always UTF-8, so this never fails.
        guard let kept = try String(bytes: JSONEncoder().encode(signIn), encoding: .utf8) else {
            throw TrackerAccountError.invalidToken
        }
        try secrets.save(kept, for: account.keychainItemID)
    }

    /// Removes `account`: its Keychain item first, if its kind has one, then
    /// the account. Its projects lose it and their scope, and its issue links
    /// lose it.
    ///
    /// When the item cannot be removed, the account and its projects stay, so
    /// it can be removed again. Its sign-in may be gone by then: an app with a
    /// team tries both keychains, see ``MovingSecrets/removeSecret(for:)``.
    public func remove(_ account: TrackerAccount) throws {
        if account.kind.hasSignIn {
            try secrets.removeSecret(for: account.keychainItemID)
        }
        // The delete rule clears only the account, and a scope without it means nothing.
        for project in account.projects ?? [] {
            project.useTracker(nil)
        }
        try TimeCopyRoster(context: context).leave(account)
        context.delete(account)
        try context.save()
    }

    /// The sign-in kept for the Jira `account`. Throws
    /// ``TrackerAccountError/signInMissing`` when there is none or it cannot be read.
    public func jiraSignIn(for account: TrackerAccount) throws -> JiraSignIn {
        try signIn(for: account)
    }

    /// The sign-in kept for `account`, decoded. Throws
    /// ``TrackerAccountError/signInMissing`` when there is none or it cannot be read.
    private func signIn<SignIn: Decodable>(for account: TrackerAccount) throws -> SignIn {
        // An item that does not decode is as good as none: the account has to be added again.
        guard let kept = try secrets.secret(for: account.keychainItemID),
              let signIn = try? JSONDecoder().decode(SignIn.self, from: Data(kept.utf8))
        else { throw TrackerAccountError.signInMissing }
        return signIn
    }

    /// The site `signIn`, kept for the Jira `account`, may be sent to: the one
    /// in its item, and only while the account's address still names it, since
    /// anything that can write the store can change that address.
    ///
    /// An item kept before sites were takes the account's address, once. When
    /// the Keychain refuses that, its error is thrown and the next call tries again.
    private func site(of signIn: JiraSignIn, for account: TrackerAccount) throws -> URL {
        let address = JiraSite.address(from: account.baseAddress)
        if let kept = signIn.site {
            guard let site = JiraSite.address(from: kept), site == address else {
                throw TrackerAccountError.siteMismatch
            }
            return site
        }
        guard let address else { throw TrackerAccountError.invalidSiteAddress }
        var signIn = signIn
        signIn.site = address.absoluteString
        try keep(signIn, for: account)
        return address
    }

    /// The adapter for `account`, with listing and search in `scope`, or
    /// anywhere with `nil`, sending its requests through `transport` and
    /// waiting on `clock`. The Tasks app is reached through `tasksApp`, or
    /// not at all with `nil`, as on a Mac without it, see ``TasksAppError/notInstalled``.
    ///
    /// Reads the account's sign-in, if its kind has one, which only ever goes
    /// to the host it was given for. A Jira account's goes to the site kept with it, and
    /// ``TrackerAccountError/siteMismatch`` is thrown when the account's
    /// address is another. A Trello account's goes to `trelloAddress`,
    /// Trello's API unless the caller names a stand-in, whatever address is
    /// stored. Throws too when the address or the sign-in is not usable, and
    /// for an account of own tasks, which has none.
    public func tracker(
        for account: TrackerAccount, scope: String?, trelloAddress: String = TrelloTracker.defaultAddress,
        transport: any HTTPFetching, clock: any Clock<Duration>, tasksApp: (any TasksAppCalling)? = nil,
    ) throws -> any IssueTracking {
        switch account.kind {
        case .jira:
            let signIn = try jiraSignIn(for: account)
            return try JiraTracker(
                site: site(of: signIn, for: account), signIn: signIn, scope: scope, transport: transport, clock: clock,
            )
        case .trello:
            let kept: TrelloSignIn = try signIn(for: account)
            // Checked again, because it goes into a header: an item changed
            // outside the app is as good as none.
            guard let signIn = try? Self.trelloSignIn(key: kept.key, token: kept.token) else {
                throw TrackerAccountError.signInMissing
            }
            return try TrelloTracker(
                address: trelloAddress, signIn: signIn, board: scope, transport: transport, clock: clock,
            )
        case .tasksApp:
            guard let tasksApp else { throw TasksAppError.notInstalled }
            return try TasksAppTracker(address: account.baseAddress, project: scope, program: tasksApp)
        case .ownTasks:
            // No account is of own tasks, which live in the app: one that
            // says so has no sign-in to reach anything with.
            throw TrackerAccountError.signInMissing
        }
    }

    /// Whether `text` is 1 to ``maximumLength`` bytes with no whitespace or control character.
    private static func isPlain(_ text: String) -> Bool {
        (1 ... maximumLength).contains(text.utf8.count) && !text.holdsSpaceOrControl
    }
}

/// What a project's Tracker menu offers: no tracker, one tracker account, or
/// own tasks alone.
public enum TrackerChoice: Hashable, Sendable {
    /// No tracker, so its blocks and entries name only issues typed by hand.
    case none
    /// The tracker account with this identifier, with own tasks beside it
    /// or not, as ``SchemaV16/Project/usesOwnTasks`` says.
    case account(UUID)
    /// Own tasks, with no tracker account.
    case ownTasks
}

public extension Project {
    /// Takes `account` as the project's tracker, or none with `nil`. Another
    /// account clears the scope, which named a place in the one before.
    ///
    /// When the project's time was also written to `account`, that ends at
    /// `now`, see ``SchemaV21/TimeCopyPlace/becameOwnAt``. An account that is
    /// new, or none, takes no such time, so it needs no `now`.
    func useTracker(_ account: TrackerAccount?, at now: Date? = nil) {
        guard account?.id != trackerAccount?.id else { return }
        trackerAccount = account
        trackerScope = nil
        let projectID = id
        // Failing is fine: only a note in the project's form hangs on it, and the change itself goes on.
        let places = try? modelContext?.fetch(FetchDescriptor<TimeCopyPlace>(
            predicate: #Predicate { $0.projectID == projectID },
        ))
        for place in places ?? [] {
            place.becameOwnAt = place.trackerAccountID == account?.id ? now : nil
        }
    }

    /// What the project's Tracker menu shows as chosen: its account when it
    /// has one, whether own tasks are on beside it or not, else own tasks
    /// when they are on, else none.
    var trackerChoice: TrackerChoice {
        if let trackerAccount {
            return .account(trackerAccount.id)
        }
        return usesOwnTasks ? .ownTasks : .none
    }

    /// Takes `choice` from the Tracker menu at `now`, with its account among
    /// `accounts`, see ``useTracker(_:at:)``. None turns own tasks off, and own tasks alone drop the
    /// account. An account leaves own tasks as they are, so choosing one
    /// never hides the project's tasks.
    func choose(_ choice: TrackerChoice, among accounts: [TrackerAccount], at now: Date? = nil) {
        switch choice {
        case .none:
            useTracker(nil)
            usesOwnTasks = false
        case let .account(id):
            useTracker(accounts.first { $0.id == id }, at: now)
        case .ownTasks:
            useTracker(nil)
            usesOwnTasks = true
        }
    }
}
