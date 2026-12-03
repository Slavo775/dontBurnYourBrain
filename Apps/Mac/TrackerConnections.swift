import DontBurnCore
import Foundation
import SwiftData

/// The issue trackers' sign-ins and adapters, shared by Settings' Trackers
/// tab and the project form.
///
/// With the sample data the sign-ins stay in memory and every account is
/// served by ``SampleIssueTracker``, so nothing reaches the Keychain or the network.
@MainActor
@Observable
final class TrackerConnections {
    /// Where the accounts' sign-ins are kept.
    @ObservationIgnored private let secrets: any SecretStoring
    /// Whether every account is served by the sample tracker.
    @ObservationIgnored private let isSample: Bool
    /// The one session every request goes through.
    @ObservationIgnored private let fetcher = URLSessionFetcher()

    init(secrets: any SecretStoring, isSample: Bool) {
        self.secrets = secrets
        self.isSample = isSample
    }

    /// The connections of this launch: in memory with the sample data,
    /// otherwise in the Keychain under a service named after the bundle
    /// identifier, so Dev never reads Release's items. `nil` without a bundle
    /// identifier, when there is no service to name.
    static func current(sampleData: Bool) -> TrackerConnections? {
        if sampleData {
            return .sample
        }
        return Bundle.main.bundleIdentifier.map {
            TrackerConnections(secrets: KeychainSecrets(service: "\($0).trackers"), isSample: false)
        }
    }

    /// Connections for the sample data and previews.
    static var sample: TrackerConnections {
        TrackerConnections(secrets: InMemorySecrets(), isSample: true)
    }

    /// The accounts of `context`.
    func roster(_ context: ModelContext) -> TrackerAccountRoster {
        TrackerAccountRoster(context: context, secrets: secrets)
    }

    /// The adapter for `account`, listing and searching in `scope`. Reads its sign-in.
    func tracker(
        for account: TrackerAccount, scope: String? = nil, in context: ModelContext,
    ) throws -> any IssueTracking {
        if isSample {
            return SampleIssueTracker()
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
        case .invalidToken: String(localized: "Enter the API token, with no spaces.")
        case .signInMissing:
            String(localized: "The sign-in of this account is not in the Keychain. Remove it and add it again.")
        case .kindNotSupported: String(localized: "This kind of tracker is not supported yet.")
        }
    }
}
