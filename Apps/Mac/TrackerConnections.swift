import DontBurnCore
import Foundation
import os
import SwiftData
import SwiftUI

/// The sample trackers, which answer for every account with the sample data.
@MainActor
protocol SampleTracking: AnyObject {
    /// The address of the made-up Tasks app, and its projects.
    var tasksApp: (address: String, projects: [TrackerScope]) { get }

    /// The sample tracker of `kind`, the same one for the launch, or throws
    /// when a check asks for a Keychain that refuses.
    func tracker(of kind: TrackerKind) throws -> any IssueTracking
    /// A tracker that takes what was typed for a new Jira account.
    func newJiraTracker() -> any IssueTracking
}

/// The issue trackers' sign-ins and adapters, shared by Settings' Trackers
/// tab and the project form.
///
/// With the sample data the sign-ins stay in memory and every account is
/// served by a sample tracker, see ``SampleTracking``, so nothing reaches the
/// Keychain or the network. The exceptions are the Dev build's stand-ins for
/// Trello and Jira on this Mac: an account at one of their addresses reaches
/// it. So does the Tasks app's account when the Dev build has a folder of
/// made-up tasks for it.
@MainActor
@Observable
final class TrackerConnections {
    /// Where the accounts' sign-ins are kept.
    @ObservationIgnored private let secrets: any SecretStoring
    /// Whether macOS asks for the login password before a sign-in is read
    /// after an update, see ``DontBurnCore/AppSecrets/asksForPassword``.
    @ObservationIgnored let asksForPassword: Bool
    /// The sample trackers that serve the accounts, or `nil` for the real ones.
    @ObservationIgnored private let samples: (any SampleTracking)?
    /// The Dev build's stand-in for Trello's API, on this Mac, or `nil`.
    @ObservationIgnored private let trelloStandIn: String?
    /// The Dev build's stand-in for Jira's API, on this Mac, or `nil`.
    @ObservationIgnored private let jiraStandIn: String?
    /// The Tasks app on this Mac, or `nil` when it is never reached, as with
    /// the sample data and in a Dev build without a folder of made-up tasks.
    @ObservationIgnored private let tasksApp: (any TasksAppReaching)?
    /// The one session every request goes through.
    @ObservationIgnored private let fetcher = URLSessionFetcher()
    /// Whether time goes to the Tasks app by itself, and since when.
    @ObservationIgnored let writesTime: WritesTimeSetting
    /// Which projects' time the Tasks app sends on, so it does not go from here.
    @ObservationIgnored let timeForwarding: TimeForwarding
    /// The open tasks the command bar starts blocks on, see ``readOpenIssues(in:)``.
    @ObservationIgnored let openIssues = OpenIssueList()
    /// The time review's sender of worklogs for each store, see ``worklogSender(in:)``.
    @ObservationIgnored private var worklogSenders: [ObjectIdentifier: WorklogSender] = [:]
    /// The issue titles Proposed and Time review look up, for each store, see ``issueTitles(in:)``.
    @ObservationIgnored private var titles: [ObjectIdentifier: IssueTitles] = [:]

    init(
        secrets: any SecretStoring, asksForPassword: Bool = true, samples: (any SampleTracking)? = nil,
        trelloStandIn: String? = nil, jiraStandIn: String? = nil, tasksApp: (any TasksAppReaching)? = nil,
        defaults: UserDefaults? = nil,
    ) {
        self.secrets = secrets
        self.asksForPassword = asksForPassword
        let writesTime = WritesTimeSetting(defaults: defaults)
        self.writesTime = writesTime
        let key = "trackers.timeSentElsewhere"
        timeForwarding = TimeForwarding(
            kept: defaults?.data(forKey: key), keep: { defaults?.set($0, forKey: key) },
            writesTime: { writesTime.since != nil },
        )
        self.samples = samples
        self.trelloStandIn = trelloStandIn
        self.jiraStandIn = jiraStandIn
        self.tasksApp = tasksApp
    }

    /// The connections of this launch: in memory with `samples`, those of the
    /// sample data, otherwise in the Keychain under a service named after the bundle
    /// identifier, so Dev never reads Release's items, as
    /// ``DontBurnCore/AppSecrets`` keeps them. `nil` without a bundle
    /// identifier, when there is no service to name.
    ///
    /// Only the Dev build takes `trelloStandIn`, from `-DontBurnTrelloAddress`,
    /// and only as plain `http` on this Mac, for every Trello account. It takes
    /// `jiraStandIn`, from `-DontBurnJiraAddress`, by the same rule, for Jira
    /// accounts at that address, see ``useJiraStandIn(in:)``. It reaches the
    /// Tasks app only with `tasksFolder`, a folder of made-up tasks, from
    /// `-DontBurnTasksFolder`, so it never works with the owner's own, see
    /// ``DontBurnCore/ProfileStandIn/folder(from:home:)``.
    static func current(
        samples: (any SampleTracking)?, trelloStandIn: String?, jiraStandIn: String? = nil, tasksFolder: String? = nil,
    ) -> TrackerConnections? {
        // Both stand-ins take the same address: plain `http` on this Mac.
        let standIn = BuildInfo.isDevBuild ? trelloStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        let jira = BuildInfo.isDevBuild ? jiraStandIn.flatMap(TrelloStandIn.address(from:)) : nil
        let trial = tasksFolder.flatMap { ProfileStandIn.folder(from: $0, home: NSHomeDirectory()) }
        let devTasks = trial.map { TasksAppProgram(folder: $0) }
        let tasksApp = BuildInfo.isDevBuild ? devTasks : TasksAppProgram(folder: nil)
        if let samples {
            return TrackerConnections(
                secrets: InMemorySecrets(), samples: samples, trelloStandIn: standIn, jiraStandIn: jira,
                tasksApp: devTasks,
            )
        }
        return Bundle.main.bundleIdentifier.map {
            let secrets = AppSecrets(service: "\($0).trackers")
            return TrackerConnections(
                secrets: secrets.store, asksForPassword: secrets.asksForPassword, trelloStandIn: standIn,
                jiraStandIn: jira, tasksApp: tasksApp, defaults: .standard,
            )
        }
    }

    #if DEBUG
    /// With the sample data and the Jira stand-in, moves the sample Jira
    /// accounts of `context` to the stand-in, each with a made-up sign-in in
    /// memory, so the sample review day goes to the stand-in, whose worklogs
    /// start as ``SampleData/sentWorklogs``. Does nothing otherwise, and
    /// logs why it failed.
    func useJiraStandIn(in context: ModelContext) {
        guard samples != nil, let jiraStandIn else { return }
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
            Logger.app("trackers")
                .error("Could not move the sample Jira account to the stand-in: \(error.localizedDescription)")
        }
    }

    /// Connections for the sample data and previews.
    static var sample: TrackerConnections {
        TrackerConnections(secrets: InMemorySecrets(), samples: SampleTrackers())
    }
    #endif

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
        let isTasksApp = account.kind == .tasksApp
        if let samples = isTasksApp ? tasksAppSamples : sampleTrackers(at: account.baseAddress) {
            return try samples.tracker(of: account.kind)
        }
        return try roster(context).tracker(
            for: account, scope: scope, trelloAddress: trelloAddress, transport: fetcher, clock: ContinuousClock(),
            tasksApp: tasksApp,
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
        let sender = WorklogSender(
            context: context, timeZone: .autoupdatingCurrent, forwarding: timeForwarding,
        ) { [unowned self] in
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
            Logger.app("trackers")
                .info("Making the tracker of account \(account.id.uuidString, privacy: .public) for issue titles")
            return try tracker(for: account, scope: scope, in: context)
        }
        self.titles[ObjectIdentifier(context)] = titles
        return titles
    }

    /// Reads the open tasks that the command bar offers, from the accounts
    /// in `context` whose tracker gives them all at once, when something
    /// changed there. That is the Tasks app alone, so no sign-in is read.
    func readOpenIssues(in context: ModelContext) async {
        // With accounts that can't be read, or a tracker that can't be made, the bar offers no such task.
        let accounts = (try? context.fetch(FetchDescriptor<TrackerAccount>())) ?? []
        let able = accounts.filter { $0.kind.capabilities.contains(.listOpenIssues) }
        await openIssues.read(able.compactMap { account in
            (try? tracker(for: account, in: context)).map { (account.id, $0) }
        })
    }

    /// Whether `account`'s tracker keeps time, so its projects' time shows in
    /// the time review. Asks its kind, so it reads no sign-in, and the window
    /// that asks on every draw never makes the Keychain ask by itself.
    func keepsTime(_ account: TrackerAccount) -> Bool {
        account.kind.capabilities.contains(.keepTime)
    }

    /// The time review of the day that holds `day`, read from `context` at
    /// `now`: the time of the trackers that keep it, and what goes there by
    /// itself as its switch says.
    func review(of day: Date, in context: ModelContext, at now: Date) throws -> TimeReview {
        try TimeReview(
            day: day, in: context, now: now, calendar: .current, writesSince: writesTime.since,
            keepsTime: { keepsTime($0) },
            forward: { try timeForwarding.forward(of: $0, on: $1, in: context) },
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
        if let samples = sampleTrackers(at: site.absoluteString) {
            return samples.newJiraTracker()
        }
        return JiraTracker(site: site, signIn: signIn, scope: nil, transport: fetcher, clock: ContinuousClock())
    }

    /// Adds a Trello account for `key` and `token` once Trello accepts them,
    /// named after the member they belong to. Cancelled before Trello
    /// answers, it adds nothing.
    @discardableResult
    func addTrello(key: String, token: String, in context: ModelContext) async throws -> TrackerAccount {
        let signIn = try TrackerAccountRoster.trelloSignIn(key: key, token: token)
        let name = if sampleTrackers(at: trelloAddress) != nil {
            // No request with the sample data: the account takes its kind's name.
            ""
        } else {
            try await TrelloTracker(
                address: trelloAddress, signIn: signIn, board: nil, transport: fetcher, clock: ContinuousClock(),
            ).memberName()
        }
        return try roster(context).addTrello(key: key, token: token, address: trelloAddress, displayName: name)
    }

    /// The kinds of account Settings offers to add beside `accounts`: every
    /// one that is reached through an account, and the Tasks app only while
    /// it is on this Mac and not connected yet.
    func newAccountKinds(beside accounts: [TrackerAccount]) -> [TrackerKind] {
        TrackerKind.allCases.filter { kind in
            guard kind == .tasksApp else { return kind.hasAccounts }
            return !accounts.contains { $0.kind == kind } && (tasksAppSamples != nil || tasksApp?.isInstalled == true)
        }
    }

    /// Connects the Tasks app on this Mac, once its program says whose tasks
    /// it works with, and returns their account. When these are not the ones
    /// it was connected to before, that account gives way, see
    /// ``DontBurnCore/TrackerAccountRoster/connectTasksApp(at:scopes:)``.
    /// Cancelled before the program answers, it connects nothing.
    @discardableResult
    func connectTasksApp(in context: ModelContext) async throws -> TrackerAccount {
        if let sample = tasksAppSamples?.tasksApp {
            return try roster(context).connectTasksApp(at: sample.address, scopes: sample.projects)
        }
        guard let tasksApp else { throw TasksAppError.notInstalled }
        let address = try await TasksAppTracker.address(through: tasksApp)
        let scopes = try await TasksAppTracker(address: address, project: nil, program: tasksApp).scopes()
        return try roster(context).connectTasksApp(at: address, scopes: scopes)
    }

    /// The sample trackers when they stand in for the Tasks app too: with the
    /// sample data, unless the Dev build has a folder of made-up tasks for the real one.
    private var tasksAppSamples: (any SampleTracking)? {
        tasksApp == nil ? samples : nil
    }

    /// The sample trackers when they serve an account at `address`: with the
    /// sample data, every one but the stand-ins'.
    private func sampleTrackers(at address: String) -> (any SampleTracking)? {
        address != trelloStandIn && address != jiraStandIn ? samples : nil
    }
}

extension EnvironmentValues {
    /// The issue trackers' connections, for the window's issue pickers, or
    /// `nil` for none: then a picker offers the recent issues and a typed key only.
    @Entry var trackers: TrackerConnections?
}
