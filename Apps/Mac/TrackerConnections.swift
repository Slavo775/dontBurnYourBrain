import DontBurnCore
import Foundation
import SwiftData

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
    /// The one session every request goes through.
    @ObservationIgnored private let fetcher = URLSessionFetcher()

    init(secrets: any SecretStoring, isSample: Bool, trelloStandIn: String? = nil) {
        self.secrets = secrets
        self.isSample = isSample
        self.trelloStandIn = trelloStandIn
    }

    /// The connections of this launch: in memory with the sample data,
    /// otherwise in the Keychain under a service named after the bundle
    /// identifier, so Dev never reads Release's items. `nil` without a bundle
    /// identifier, when there is no service to name.
    ///
    /// Only the Dev build takes `trelloStandIn`, from `-DontBurnTrelloAddress`,
    /// and only as plain `http` on this Mac, for new Trello accounts.
    static func current(sampleData: Bool, trelloStandIn: String?) -> TrackerConnections? {
        let standIn = BuildInfo.isDevBuild ? trelloStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        if sampleData {
            return TrackerConnections(secrets: InMemorySecrets(), isSample: true, trelloStandIn: standIn)
        }
        return Bundle.main.bundleIdentifier.map {
            TrackerConnections(
                secrets: KeychainSecrets(service: "\($0).trackers"), isSample: false, trelloStandIn: standIn,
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
            return SampleData.tracker(for: account.kind)
        }
        return try roster(context).tracker(
            for: account, scope: scope, transport: fetcher, clock: ContinuousClock(),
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
        // Nobody types Trello's address: only a kept account's can be wrong.
        case TrackerAccountError.invalidSiteAddress:
            String(localized: "This account's Trello address can't be used. Remove the account and add it again.")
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
