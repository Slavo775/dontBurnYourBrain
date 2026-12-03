import DontBurnCore
import Foundation
import SwiftData
import Synchronization

/// The issue trackers' sign-ins and adapters, shared by Settings' Trackers
/// tab and the project form.
///
/// With the sample data the sign-ins stay in memory and every account is
/// served by a sample tracker, ``SampleData/tracker(for:)``, so nothing
/// reaches the Keychain or the network. The one exception is the Dev build's
/// stand-in for Trello on this Mac: an account added against it reaches it.
@MainActor
@Observable
final class TrackerConnections {
    /// Where the accounts' sign-ins are kept.
    @ObservationIgnored private let secrets: any SecretStoring
    /// Whether the accounts are served by the sample trackers.
    @ObservationIgnored private let isSample: Bool
    /// The Dev build's stand-in for Trello's API, on this Mac, or `nil`.
    @ObservationIgnored private let trelloStandIn: String?
    /// What the sample trackers do with every request, or `nil` to answer it.
    @ObservationIgnored private let sampleState: SampleTrackerState?
    /// The one session every request goes through.
    @ObservationIgnored private let fetcher = URLSessionFetcher()

    init(
        secrets: any SecretStoring, isSample: Bool, trelloStandIn: String? = nil,
        sampleState: SampleTrackerState? = nil,
    ) {
        self.secrets = secrets
        self.isSample = isSample
        self.trelloStandIn = trelloStandIn
        self.sampleState = sampleState
    }

    /// The connections of this launch: in memory with the sample data,
    /// otherwise in the Keychain under a service named after the bundle
    /// identifier, so Dev never reads Release's items, each sign-in read from
    /// it once. `nil` without a bundle identifier, when there is no service
    /// to name.
    ///
    /// Only the Dev build takes `trelloStandIn`, from `-DontBurnTrelloAddress`,
    /// and only as plain `http` on this Mac, for new Trello accounts. Only the
    /// Dev build with the sample data takes `sampleState`, from
    /// `-DontBurnTrackerState failing` or `loading`, which makes every sample
    /// tracker fail every request, or answer none.
    static func current(sampleData: Bool, trelloStandIn: String?, sampleState: String? = nil) -> TrackerConnections? {
        let standIn = BuildInfo.isDevBuild ? trelloStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        if sampleData {
            let state = BuildInfo.isDevBuild ? sampleState.flatMap(SampleTrackerState.init(rawValue:)) : nil
            return TrackerConnections(
                secrets: InMemorySecrets(), isSample: true, trelloStandIn: standIn, sampleState: state,
            )
        }
        return Bundle.main.bundleIdentifier.map {
            TrackerConnections(
                secrets: RememberedSecrets(KeychainSecrets(service: "\($0).trackers")), isSample: false,
                trelloStandIn: standIn,
            )
        }
    }

    /// Connections for the sample data and previews.
    static var sample: TrackerConnections {
        TrackerConnections(secrets: InMemorySecrets(), isSample: true)
    }

    /// Where a new Trello account reaches Trello: its API, or the stand-in.
    private var trelloAddress: String {
        trelloStandIn ?? TrelloTracker.defaultAddress
    }

    /// The accounts of `context`.
    func roster(_ context: ModelContext) -> TrackerAccountRoster {
        TrackerAccountRoster(context: context, secrets: secrets)
    }

    /// The adapter for `account`, listing and searching in `scope`. Reads its sign-in.
    func tracker(
        for account: TrackerAccount, scope: String? = nil, in context: ModelContext,
    ) throws -> any IssueTracking {
        if isSampled(account.baseAddress) {
            let sample = SampleData.tracker(for: account.kind)
            return sampleState.map { StalledSampleTracker(state: $0, capabilities: sample.capabilities) } ?? sample
        }
        return try roster(context).tracker(
            for: account, scope: scope, transport: fetcher, clock: ContinuousClock(),
        )
    }

    /// The tracker of `account`, listing and searching in `scope`, as the
    /// issue picker and the sessions' lookups take it: its name, its kind,
    /// and its adapter, or why the adapter could not be made.
    func pickerTracker(for account: TrackerAccount, scope: String?, in context: ModelContext) -> IssuePicker.Tracker {
        IssuePicker.Tracker(
            name: account.displayName.shownName, kind: account.kind,
            adapter: Result { try tracker(for: account, scope: scope, in: context) },
        )
    }

    /// The adapter for a Jira account not yet added, to test what was typed.
    func jiraTracker(site: URL, signIn: JiraSignIn) -> any IssueTracking {
        if isSample {
            return SampleIssueTracker()
        }
        return JiraTracker(site: site, signIn: signIn, scope: nil, transport: fetcher, clock: ContinuousClock())
    }

    /// Adds a Trello account for `key` and `token` once Trello accepts them,
    /// named after the member they belong to. Cancelled before Trello
    /// answers, it adds nothing.
    @discardableResult
    func addTrello(key: String, token: String, in context: ModelContext) async throws -> TrackerAccount {
        let signIn = try TrackerAccountRoster.trelloSignIn(key: key, token: token)
        let name = if isSampled(trelloAddress) {
            // No request with the sample data: the account takes its kind's name.
            ""
        } else {
            try await TrelloTracker(
                address: trelloAddress, signIn: signIn, board: nil, transport: fetcher, clock: ContinuousClock(),
            ).memberName()
        }
        return try roster(context).addTrello(key: key, token: token, address: trelloAddress, displayName: name)
    }

    /// Whether an account at `address` is served by a sample tracker: with
    /// the sample data, every one but the stand-in's.
    private func isSampled(_ address: String) -> Bool {
        isSample && address != trelloStandIn
    }
}

/// The secrets of `base`, each kept in memory once it was read, for the
/// app's run, so a sign-in is read from the Keychain once: each read may ask
/// the owner for his login password. A read that failed or found nothing is
/// not kept, so the next one, such as the owner's, asks again.
private final class RememberedSecrets: SecretStoring {
    private let base: any SecretStoring
    private let read = Mutex<[String: String]>([:])

    init(_ base: any SecretStoring) {
        self.base = base
    }

    func secret(for reference: String) throws -> String? {
        if let secret = read.withLock({ $0[reference] }) {
            return secret
        }
        let secret = try base.secret(for: reference)
        read.withLock { $0[reference] = secret }
        return secret
    }

    func save(_ secret: String, for reference: String) throws {
        try base.save(secret, for: reference)
        read.withLock { $0[reference] = secret }
    }

    func removeSecret(for reference: String) throws {
        read.withLock { $0[reference] = nil }
        try base.removeSecret(for: reference)
    }
}

/// A sample tracker that fails every request as an unreachable one does, or
/// answers none, for `-DontBurnTrackerState`, so a check sees a tracker that
/// is down or slow with the sample data.
private struct StalledSampleTracker: IssueTracking {
    let state: SampleTrackerState
    let capabilities: Set<TrackerCapability>

    func checkSignIn() async throws {
        try await answer() as Void
    }

    func scopes() async throws -> [TrackerScope] {
        try await answer()
    }

    func myIssues() async throws -> [Issue] {
        try await answer()
    }

    func search(_: String) async throws -> [Issue] {
        try await answer()
    }

    func issue(for _: String) async throws -> Issue? {
        try await answer()
    }

    /// Fails at once, or, loading, only once a day has passed, unless the
    /// request is cancelled first, as when the picker or the panel closes.
    private func answer<Value>() async throws -> Value {
        if state == .loading {
            // Stands in for a tracker that never answers. Cancelling the
            // request ends the wait, so nothing is blocked.
            try await Task.sleep(for: .seconds(24 * 60 * 60))
        }
        throw IssueTrackerError.unreachable
    }
}

extension Error {
    /// What the user reads about a tracker's error: what failed and what to do.
    var trackerMessage: String {
        switch self {
        case let error as IssueTrackerError: error.message
        case let error as TrackerAccountError: error.message
        case let error as SecretStoreError: error.message
        default: String(localized: "Something went wrong. Try again.")
        }
    }

    /// What the user reads about an error of a tracker of `kind`: Trello's
    /// own words where Jira's, which name a site and an email, would mislead.
    func trackerMessage(for kind: TrackerKind) -> String {
        guard kind == .trello else { return trackerMessage }
        return switch self as any Error {
        case IssueTrackerError.signInRefused:
            String(localized: "Trello refused the API key or the token. Check both, or get a new token.")
        case IssueTrackerError.unreachable:
            String(localized: "Trello could not be reached. Check the network, then try again.")
        case IssueTrackerError.unexpectedResponse:
            String(localized: "Trello sent an answer the app can't read. Try again later.")
        case TrackerAccountError.invalidToken:
            String(localized: "Enter the token, with letters and digits only.")
        default: trackerMessage
        }
    }
}

private extension SecretStoreError {
    var message: String {
        switch self {
        case let .keychain(status): String(localized: "The Keychain refused (error \(Int(status))). Try again.")
        }
    }
}

private extension IssueTrackerError {
    var message: String {
        switch self {
        case .unsupported: String(localized: "This tracker can't do that.")
        case .signInRefused:
            String(localized: "The site refused the email or the API token. Check both, or create a new token.")
        case .noPermission:
            String(localized: "This account has no permission for that. Ask the site's admin for access.")
        case .scopeNotVisible:
            String(localized: "This account can't see the project chosen for it, or it is gone. Choose another one.")
        case .notFound: String(localized: "No tracker answered at this address. Check the site address.")
        case .unreachable:
            String(localized: "The site could not be reached. Check the network and the site address, then try again.")
        case .busy: String(localized: "The site is busy. Try again in a few minutes.")
        case .unexpectedResponse:
            String(localized: "The site sent an answer the app can't read. Check the site address, or try again later.")
        }
    }
}

private extension TrackerAccountError {
    var message: String {
        switch self {
        case .invalidSiteAddress: String(localized: "Enter the site's address, such as https://acme.atlassian.net.")
        case .invalidEmail: String(localized: "Enter the email you sign in to the site with.")
        case .invalidKey: String(localized: "Enter the API key, with letters and digits only.")
        case .invalidToken: String(localized: "Enter the API token, with no spaces.")
        case .signInMissing:
            String(localized: "The sign-in of this account is not in the Keychain. Remove it and add it again.")
        }
    }
}
