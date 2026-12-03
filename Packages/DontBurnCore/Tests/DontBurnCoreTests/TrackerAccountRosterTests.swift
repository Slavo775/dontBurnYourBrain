@testable import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

/// Secrets in memory that keep every call, and refuse to save or to remove when told to.
final class RecordingSecrets: SecretStoring {
    struct Refusal: Error {}

    private let kept = InMemorySecrets()
    private let calls = Mutex([String]())
    private let refusesSave: Bool
    private let refusesRemoval: Bool

    init(refusesSave: Bool = false, refusesRemoval: Bool = false) {
        self.refusesSave = refusesSave
        self.refusesRemoval = refusesRemoval
    }

    var log: [String] {
        calls.withLock { $0 }
    }

    func secret(for reference: String) -> String? {
        kept.secret(for: reference)
    }

    func save(_ secret: String, for reference: String) throws {
        calls.withLock { $0.append("save \(reference)") }
        guard !refusesSave else { throw Refusal() }
        kept.save(secret, for: reference)
    }

    func removeSecret(for reference: String) throws {
        calls.withLock { $0.append("remove \(reference)") }
        guard !refusesRemoval else { throw Refusal() }
        kept.removeSecret(for: reference)
    }
}

func accounts(in container: ModelContainer) throws -> [TrackerAccount] {
    try ModelContext(container).fetch(FetchDescriptor<TrackerAccount>())
}

private let email = acmeSignIn.email
private let token = acmeSignIn.token

// MARK: - What was typed

@Test func `a typed sign-in is trimmed and its site becomes the root`() throws {
    let (site, signIn) = try TrackerAccountRoster.jiraSignIn(
        siteAddress: " https://ACME.example/jira/browse/ACM-412 ", email: " \(email)\n", token: "\t\(token) ",
    )

    #expect(site.absoluteString == "https://acme.example")
    #expect(signIn == acmeSignIn)
}

@Test(arguments: ["http://acme.example", ""])
func `a sign-in with a wrong site is refused before its email and token are read`(site: String) {
    #expect(throws: TrackerAccountError.invalidSiteAddress) {
        try TrackerAccountRoster.jiraSignIn(siteAddress: site, email: "", token: "")
    }
}

@Test(arguments: ["", "  ", "dev", "dev \(email)", String(repeating: "a", count: 1020) + "@acme"])
func `a sign-in with an email that is empty, has no at sign, holds a space or is too long is refused`(
    typed: String,
) {
    #expect(throws: TrackerAccountError.invalidEmail) {
        try TrackerAccountRoster.jiraSignIn(siteAddress: "https://acme.example", email: typed, token: "")
    }
}

@Test(arguments: ["", "   ", "acme made up", "acme\u{0}token", String(repeating: "t", count: 1025)])
func `a token that is empty, holds a space or a control character, or is too long is refused`(typed: String) {
    #expect(throws: TrackerAccountError.invalidToken) {
        try TrackerAccountRoster.jiraSignIn(siteAddress: "https://acme.example", email: email, token: typed)
    }
}

// MARK: - Adding

@Test func `adding a Jira account keeps the sign-in under its item and the account in the store`() throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)

    let account = try roster.addJira(
        siteAddress: "acme.example/", email: email, token: token, displayName: "Acme Jira",
    )

    let stored = try #require(accounts(in: container).first)
    #expect(try accounts(in: container).count == 1)
    #expect(stored.id == account.id)
    #expect(stored.kind == .jira)
    #expect(stored.baseAddress == "https://acme.example")
    #expect(stored.displayName == "Acme Jira")
    #expect(secrets.log == ["save \(account.keychainItemID)"])
    #expect(try roster.jiraSignIn(for: stored) == acmeSignIn)
    #expect(!stored.baseAddress.contains(token) && !stored.displayName.contains(token))
}

@Test(arguments: ["", "   ", "\n"])
func `an account added without a name is named after its site's host`(name: String) throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())

    let account = try roster.addJira(
        siteAddress: "https://acme.example:8443", email: email, token: token, displayName: name,
    )

    #expect(account.displayName == "acme.example")
}

@Test func `two accounts each keep their own sign-in`() throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())
    let globexEmail = ["dev", "globex.example"].joined(separator: "@")

    let acme = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    let globex = try roster.addJira(
        siteAddress: "https://globex.example", email: globexEmail, token: "globex-made-up-token", displayName: "",
    )

    #expect(acme.keychainItemID != globex.keychainItemID)
    #expect(try roster.jiraSignIn(for: acme) == acmeSignIn)
    #expect(try roster.jiraSignIn(for: globex) == JiraSignIn(email: globexEmail, token: "globex-made-up-token"))
}

@Test func `a sign-in that is refused before saving leaves no item and no account`() throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)

    #expect(throws: TrackerAccountError.invalidToken) {
        try roster.addJira(siteAddress: "https://acme.example", email: email, token: "a b", displayName: "")
    }

    #expect(secrets.log.isEmpty)
    #expect(try accounts(in: container).isEmpty)
}

@Test func `a Keychain that refuses the sign-in leaves no account behind`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let roster = TrackerAccountRoster(context: context, secrets: RecordingSecrets(refusesSave: true))

    #expect(throws: RecordingSecrets.Refusal.self) {
        try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    }

    #expect(try context.fetch(FetchDescriptor<TrackerAccount>()).isEmpty)
    #expect(try accounts(in: container).isEmpty)
}

// MARK: - Removing

@Test func `removing an account deletes its item first, then the account`() throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)
    let account = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    let item = account.keychainItemID

    try roster.remove(account)

    #expect(secrets.log == ["save \(item)", "remove \(item)"])
    #expect(secrets.secret(for: item) == nil)
    #expect(try accounts(in: container).isEmpty)
}

@Test func `removing one account keeps the other's sign-in`() throws {
    let container = try ModelStore.inMemory()
    let secrets = InMemorySecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)
    let acme = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    let globex = try roster.addJira(siteAddress: "https://globex.example", email: email, token: token, displayName: "")

    try roster.remove(acme)

    #expect(secrets.secret(for: acme.keychainItemID) == nil)
    #expect(try roster.jiraSignIn(for: globex) == acmeSignIn)
    #expect(try accounts(in: container).map(\.baseAddress) == ["https://globex.example"])
}

/// Acme Jira on Web shop (ACM) and Mobile app (ACMAPP), and Globex Jira on
/// Data platform (GLX), saved in a store in memory.
private struct LinkedAccounts {
    let container: ModelContainer
    let roster: TrackerAccountRoster
    let acmeJira: TrackerAccount
    let globexJira: TrackerAccount

    init(secrets: any SecretStoring) throws {
        container = try ModelStore.inMemory()
        let context = ModelContext(container)
        roster = TrackerAccountRoster(context: context, secrets: secrets)
        acmeJira = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
        globexJira = try roster.addJira(
            siteAddress: "https://globex.example", email: email, token: token, displayName: "",
        )
        let acme = Workspace(name: "Acme", color: .teal)
        let globex = Workspace(name: "Globex", color: .indigo)
        for (name, workspace, account, scope) in [
            ("Web shop", acme, acmeJira, "ACM"), ("Mobile app", acme, acmeJira, "ACMAPP"),
            ("Data platform", globex, globexJira, "GLX"),
        ] {
            let project = Project(name: name, workspace: workspace)
            context.insert(project)
            project.useTracker(account)
            project.trackerScope = scope
        }
        try context.save()
    }

    /// Each project's name, account address and scope, read through a new context, as after a restart.
    func projects() throws -> [String: String] {
        let stored = try ModelContext(container).fetch(FetchDescriptor<Project>())
        return Dictionary(uniqueKeysWithValues: stored.map { project in
            (project.name, "\(project.trackerAccount?.baseAddress ?? "none") \(project.trackerScope ?? "none")")
        })
    }
}

@Test func `removing an account takes it and its scope off its projects, and leaves other accounts' projects`() throws {
    let linked = try LinkedAccounts(secrets: InMemorySecrets())

    try linked.roster.remove(linked.acmeJira)

    #expect(try linked.projects() == [
        "Web shop": "none none", "Mobile app": "none none", "Data platform": "https://globex.example GLX",
    ])
    #expect(try accounts(in: linked.container).map(\.baseAddress) == ["https://globex.example"])
}

@Test func `an account whose item cannot be deleted stays, and its projects keep it and their scope`() throws {
    let linked = try LinkedAccounts(secrets: RecordingSecrets(refusesRemoval: true))

    #expect(throws: RecordingSecrets.Refusal.self) { try linked.roster.remove(linked.acmeJira) }

    #expect(try linked.projects() == [
        "Web shop": "https://acme.example ACM", "Mobile app": "https://acme.example ACMAPP",
        "Data platform": "https://globex.example GLX",
    ])
    #expect(try accounts(in: linked.container).count == 2)
    #expect(try linked.roster.jiraSignIn(for: linked.acmeJira) == acmeSignIn)
}

@Test func `an account removed with no projects leaves the store's projects alone`() throws {
    let linked = try LinkedAccounts(secrets: InMemorySecrets())
    let spare = try linked.roster.addJira(
        siteAddress: "https://acme.example:8443", email: email, token: token, displayName: "",
    )

    try linked.roster.remove(spare)

    #expect(try linked.projects() == [
        "Web shop": "https://acme.example ACM", "Mobile app": "https://acme.example ACMAPP",
        "Data platform": "https://globex.example GLX",
    ])
}

// MARK: - Reading the sign-in and making the tracker

@Test(arguments: [nil, "not json", #"{"email":"dev"}"#, "{}"] as [String?])
func `an account whose item is missing or unreadable has no sign-in`(kept: String?) throws {
    let secrets = InMemorySecrets()
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: secrets)
    let account = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    if let kept {
        secrets.save(kept, for: account.keychainItemID)
    }

    #expect(throws: TrackerAccountError.signInMissing) { try roster.jiraSignIn(for: account) }
    #expect(throws: TrackerAccountError.signInMissing) {
        try roster.tracker(for: account, scope: nil, transport: FakeJira(), clock: SkippingClock())
    }
}

@Test func `a Jira account's tracker reads its site, sign-in and scope`() async throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())
    let account = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([Acme.checkout]))]])

    let tracker = try roster.tracker(for: account, scope: "ACM", transport: fake, clock: SkippingClock())
    let issues = try await tracker.myIssues()

    let basic = Data("\(email):\(token)".utf8).base64EncodedString()
    #expect(issues.map(\.key) == ["ACM-412"])
    #expect(fake.requests.first?.url?.host() == "acme.example")
    #expect(fake.requests.first?.value(forHTTPHeaderField: "Authorization") == "Basic \(basic)")
    #expect(fake.query("jql").first??.contains(#"project = "ACM""#) == true)
    #expect(tracker.capabilities.contains(.listScopes))
}

@Test func `a stored address that is no longer a valid site makes no tracker`() throws {
    let secrets = InMemorySecrets()
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: secrets)
    let account = TrackerAccount(kind: .jira, baseAddress: "http://acme.example", displayName: "Acme Jira")
    secrets.save(#"{"email":"dev","token":"t"}"#, for: account.keychainItemID)

    #expect(throws: TrackerAccountError.invalidSiteAddress) {
        try roster.tracker(for: account, scope: nil, transport: FakeJira(), clock: SkippingClock())
    }
}

@Test func `each kind of account gets its own kind's tracker`() throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())
    let jira = try roster.addJira(siteAddress: "https://acme.example", email: email, token: token, displayName: "")
    let trello = try roster.addTrello(
        key: sampleTrelloSignIn.key, token: sampleTrelloSignIn.token, address: TrelloTracker.defaultAddress,
        displayName: "",
    )

    #expect(try roster.tracker(for: jira, scope: nil, transport: FakeJira(), clock: SkippingClock()) is JiraTracker)
    #expect(try roster.tracker(for: trello, scope: nil, transport: FakeJira(), clock: SkippingClock()) is TrelloTracker)
}

// MARK: - A project's tracker

@Test func `choosing another account for a project clears its scope`() {
    let acmeJira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let globexJira = TrackerAccount(kind: .jira, baseAddress: "https://globex.example", displayName: "Globex Jira")
    let webShop = Project(name: "Web shop", workspace: nil)
    webShop.useTracker(acmeJira)
    webShop.trackerScope = "ACM"

    webShop.useTracker(globexJira)

    #expect(webShop.trackerAccount === globexJira)
    #expect(webShop.trackerScope == nil)
}

@Test func `choosing the same account again keeps the scope`() {
    let acmeJira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let webShop = Project(name: "Web shop", workspace: nil)
    webShop.useTracker(acmeJira)
    webShop.trackerScope = "ACM"

    webShop.useTracker(acmeJira)

    #expect(webShop.trackerAccount === acmeJira)
    #expect(webShop.trackerScope == "ACM")
}

@Test func `choosing no tracker clears the account and the scope, and choosing none again changes nothing`() {
    let acmeJira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let webShop = Project(name: "Web shop", workspace: nil)
    webShop.useTracker(acmeJira)
    webShop.trackerScope = "ACM"

    webShop.useTracker(nil)
    webShop.useTracker(nil)

    #expect(webShop.trackerAccount == nil)
    #expect(webShop.trackerScope == nil)
}

// MARK: - The sample tracker

@Test func `the sample tracker accepts any sign-in and lists Acme's two Jira projects`() async throws {
    let tracker: any IssueTracking = SampleIssueTracker()

    try await tracker.checkSignIn()
    #expect(try await tracker.scopes() == [
        TrackerScope(id: "ACM", name: "Acme Web Shop"), TrackerScope(id: "ACMAPP", name: "Acme Mobile App"),
    ])
    #expect(try await tracker.scopes() == SampleData.trackerScopes)
}

@Test func `the sample tracker needs listScopes for its scopes, but nothing for Test`() async throws {
    let none = SampleIssueTracker(capabilities: [])
    let lister = SampleIssueTracker(capabilities: [.listScopes])

    try await none.checkSignIn()
    await #expect(throws: IssueTrackerError.unsupported(.listScopes)) { try await none.scopes() }
    #expect(try await lister.scopes().count == 2)
    await #expect(throws: IssueTrackerError.unsupported(.listMyIssues)) { try await lister.myIssues() }
}

@Test func `the sample Web shop's scope is the first sample scope`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: Date(timeIntervalSince1970: 1_768_466_490))

    let webShop = try #require(context.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
    #expect(webShop.trackerScope == SampleData.trackerScopes.first?.id)
    #expect(webShop.trackerAccount?.kind == .jira)
}
