import DontBurnCore
import Foundation
import os
import SwiftData
import SwiftUI

/// The issue trackers' sign-ins and adapters, shared by Settings' Trackers
/// tab and the project form.
///
/// With the sample data the sign-ins stay in memory and every account is
/// served by a sample tracker, ``SampleData/tracker(for:)``, one per kind for
/// the launch, so nothing reaches the Keychain or the network. The exceptions
/// are the Dev build's stand-ins for Trello and Jira on this Mac: an account
/// at one of their addresses reaches it.
@MainActor
@Observable
final class TrackerConnections {
    /// Where the accounts' sign-ins are kept.
    @ObservationIgnored private let secrets: any SecretStoring
    /// Whether the accounts are served by the sample trackers.
    @ObservationIgnored private let isSample: Bool
    /// The Dev build's stand-in for Trello's API, on this Mac, or `nil`.
    @ObservationIgnored private let trelloStandIn: String?
    /// The Dev build's stand-in for Jira's API, on this Mac, or `nil`.
    @ObservationIgnored private let jiraStandIn: String?
    /// The sample tracker of each kind, kept for the launch, so the worklogs
    /// a sample tracker keeps last as long as the sample data.
    @ObservationIgnored private var sampleTrackers: [TrackerKind: any IssueTracking] = [:]
    /// What the sample trackers do with every request, or `nil` to answer it.
    @ObservationIgnored private let sampleState: SampleTrackerState?
    /// The one session every request goes through.
    @ObservationIgnored private let fetcher = URLSessionFetcher()
    /// The time review's sender of worklogs for each store, see ``worklogSender(in:)``.
    @ObservationIgnored private var worklogSenders: [ObjectIdentifier: WorklogSender] = [:]
    /// The issue titles Proposed and Time review look up, for each store, see ``issueTitles(in:)``.
    @ObservationIgnored private var titles: [ObjectIdentifier: IssueTitles] = [:]

    init(
        secrets: any SecretStoring, isSample: Bool, trelloStandIn: String? = nil, jiraStandIn: String? = nil,
        sampleState: SampleTrackerState? = nil,
    ) {
        self.secrets = secrets
        self.isSample = isSample
        self.trelloStandIn = trelloStandIn
        self.jiraStandIn = jiraStandIn
        self.sampleState = sampleState
    }

    /// The connections of this launch: in memory with the sample data,
    /// otherwise in the Keychain under a service named after the bundle
    /// identifier, so Dev never reads Release's items, each sign-in read from
    /// it once. `nil` without a bundle identifier, when there is no service
    /// to name.
    ///
    /// Only the Dev build takes `trelloStandIn`, from `-DontBurnTrelloAddress`,
    /// and only as plain `http` on this Mac, for every Trello account. It takes
    /// `jiraStandIn`, from `-DontBurnJiraAddress`, by the same rule, for Jira
    /// accounts at that address, see ``useJiraStandIn(in:)``. Only the Dev
    /// build with the sample data takes `sampleState`, from
    /// `-DontBurnTrackerState failing`, `loading` or `refused`, which makes
    /// every sample tracker fail every request, or answer none, or makes
    /// every sample account's tracker fail to be made, as a denied Keychain
    /// read does.
    static func current(
        sampleData: Bool, trelloStandIn: String?, jiraStandIn: String? = nil, sampleState: String? = nil,
    ) -> TrackerConnections? {
        // Both stand-ins take the same address: plain `http` on this Mac.
        let standIn = BuildInfo.isDevBuild ? trelloStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        let jira = BuildInfo.isDevBuild ? jiraStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        if sampleData {
            let state = BuildInfo.isDevBuild ? sampleState.flatMap(SampleTrackerState.init(rawValue:)) : nil
            return TrackerConnections(
                secrets: InMemorySecrets(), isSample: true, trelloStandIn: standIn, jiraStandIn: jira,
                sampleState: state,
            )
        }
        return Bundle.main.bundleIdentifier.map {
            TrackerConnections(
                secrets: RememberedSecrets(KeychainSecrets(service: "\($0).trackers")), isSample: false,
                trelloStandIn: standIn, jiraStandIn: jira,
            )
        }
    }

    /// With the sample data and the Jira stand-in, moves the sample Jira
    /// accounts of `context` to the stand-in, each with a made-up sign-in in
    /// memory, so the sample review day goes to the stand-in, whose worklogs
    /// start as ``SampleData/sentWorklogs``. Does nothing otherwise, and
    /// logs why it failed.
    func useJiraStandIn(in context: ModelContext) {
        guard isSample, let jiraStandIn else { return }
        // The stand-in reads no sign-in, and the address is written so no scan takes it for a real one.
        let signIn = JiraSignIn(
            email: ["dev", "acme.example"].joined(separator: "@"), token: "made-up-token", site: jiraStandIn,
        )
        do {
            guard let kept = try String(bytes: JSONEncoder().encode(signIn), encoding: .utf8) else { return }
            for account in try context.fetch(FetchDescriptor<TrackerAccount>()) where account.kind == .jira {
                try secrets.save(kept, for: account.keychainItemID)
                account.baseAddress = jiraStandIn
            }
            try context.save()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "trackers")
                .error("Could not move the sample Jira account to the stand-in: \(error.localizedDescription)")
        }
    }

    /// Connections for the sample data and previews.
    static var sample: TrackerConnections {
        TrackerConnections(secrets: InMemorySecrets(), isSample: true)
    }

    /// Where every Trello account reaches Trello: its API, or the stand-in.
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
            guard sampleState != .refused else { throw SecretStoreError.keychain(errSecAuthFailed) }
            let sample = sampleTrackers[account.kind] ?? SampleData.tracker(for: account.kind)
            sampleTrackers[account.kind] = sample
            return sampleState.map { StalledSampleTracker(state: $0, capabilities: sample.capabilities) } ?? sample
        }
        return try roster(context).tracker(
            for: account, scope: scope, trelloAddress: trelloAddress, transport: fetcher, clock: ContinuousClock(),
        )
    }

    /// The time review's sender of worklogs over `context`, one for the
    /// launch, so a send that outlives the view that started it still holds
    /// off another. It writes starts in the Mac's time zone as it is then.
    func worklogSender(in context: ModelContext) -> WorklogSender {
        if let sender = worklogSenders[ObjectIdentifier(context)] {
            return sender
        }
        // Unowned: the connections last for the launch, longer than any sender they keep.
        let sender = WorklogSender(context: context, timeZone: .autoupdatingCurrent) { [unowned self] in
            try tracker(for: $0, in: context)
        }
        worklogSenders[ObjectIdentifier(context)] = sender
        return sender
    }

    /// The titles Proposed and Time review look up over `context`, one for
    /// the launch, so a lookup that outlives its page still keeps its
    /// answer, and a key is looked up once. It makes each tracker as
    /// ``tracker(for:scope:in:)`` does, so a sign-in read before is read
    /// from memory, and logs each make with the account's identifier only.
    func issueTitles(in context: ModelContext) -> IssueTitles {
        if let titles = titles[ObjectIdentifier(context)] {
            return titles
        }
        // Unowned: the connections last for the launch, longer than the titles they keep.
        let titles = IssueTitles { [unowned self] account, scope in
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "trackers")
                .info("Making the tracker of account \(account.id.uuidString, privacy: .public) for issue titles")
            return try tracker(for: account, scope: scope, in: context)
        }
        self.titles[ObjectIdentifier(context)] = titles
        return titles
    }

    /// Whether `account`'s tracker keeps time, so its projects' time shows in
    /// the time review. Asks its kind, so it reads no sign-in, and the window
    /// that asks on every draw never makes the Keychain ask by itself.
    func keepsTime(_ account: TrackerAccount) -> Bool {
        account.kind.capabilities.contains(.keepTime)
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
        if isSampled(site.absoluteString) {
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
    /// the sample data, every one but the stand-ins'.
    private func isSampled(_ address: String) -> Bool {
        isSample && address != trelloStandIn && address != jiraStandIn
    }
}

extension EnvironmentValues {
    /// The issue trackers' connections, for the window's issue pickers, or
    /// `nil` for none: then a picker offers the recent issues and a typed key only.
    @Entry var trackers: TrackerConnections?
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

    func addWorklog(_: WorklogDraft, to _: String) async throws -> Worklog {
        try await answer()
    }

    func updateWorklog(_: String, on _: String, seconds _: Int, comment _: String) async throws -> Worklog {
        try await answer()
    }

    func removeWorklog(_: String, from _: String) async throws {
        try await answer() as Void
    }

    func worklog(_: String, on _: String) async throws -> Worklog? {
        try await answer()
    }

    func worklog(matching _: WorklogDraft, on _: String) async throws -> Worklog? {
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
        case .noAnswer:
            String(
                localized: "The site did not answer, so it may have taken the change. Check it there, then try again.",
            )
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
        case .siteMismatch:
            String(localized: """
            This account's address isn't the one its sign-in was saved for, so nothing was sent. \
            Remove the account and add it again.
            """)
        }
    }
}
