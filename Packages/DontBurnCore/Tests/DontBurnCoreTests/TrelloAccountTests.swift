@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

private let key = sampleTrelloSignIn.key
private let token = sampleTrelloSignIn.token

/// A Trello account kept the way ``TrackerAccountRoster/addTrello(key:token:address:displayName:)`` keeps
/// one, with `kept` in its Keychain item, or no item with `nil`.
private func trelloAccount(
    kept: String?, address: String = TrelloTracker.defaultAddress,
) throws -> (TrackerAccountRoster, TrackerAccount) {
    let secrets = InMemorySecrets()
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: secrets)
    let account = TrackerAccount(kind: .trello, baseAddress: address, displayName: "Personal Trello")
    if let kept {
        secrets.save(kept, for: account.keychainItemID)
    }
    return (roster, account)
}

private let keptSignIn = #"{"key":"acmesamplekey","token":"acmesampletoken"}"#

/// A Keychain that refuses every read.
private struct RefusingSecrets: SecretStoring {
    func secret(for _: String) throws -> String? {
        throw SecretStoreError.keychain(-25293)
    }

    func save(_: String, for _: String) throws {}
    func removeSecret(for _: String) throws {}
}

// MARK: - Adding

@Test func `adding a Trello account keeps the key and the token under its item and the account in the store`() throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)

    let account = try roster.addTrello(
        key: " \(key) ", token: "\(token)\n", address: "http://127.0.0.1:8123/", displayName: "Personal Trello",
    )

    let stored = try #require(accounts(in: container).first)
    #expect(try accounts(in: container).count == 1)
    #expect(stored.id == account.id)
    #expect(stored.kind == .trello)
    #expect(stored.baseAddress == "http://127.0.0.1:8123")
    #expect(stored.displayName == "Personal Trello")
    #expect(secrets.log == ["save \(account.keychainItemID)"])
    let kept = try #require(secrets.secret(for: account.keychainItemID))
    #expect(try JSONDecoder().decode(TrelloSignIn.self, from: Data(kept.utf8)) == sampleTrelloSignIn)
    #expect(![stored.baseAddress, stored.displayName].contains { $0.contains(key) || $0.contains(token) })
}

@Test func `a Trello account added at Trello's address keeps that address`() throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())

    let account = try roster.addTrello(
        key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "Personal Trello",
    )

    #expect(account.baseAddress == "https://api.trello.com")
}

@Test(arguments: ["", "   ", "\n"])
func `a Trello account added without a name is named Trello`(name: String) throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())

    let account = try roster.addTrello(key: key, token: token, address: TrelloTracker.defaultAddress, displayName: name)

    #expect(account.displayName == "Trello")
}

@Test(arguments: [
    ("acme key", token, TrelloTracker.defaultAddress, TrackerAccountError.invalidKey),
    (key, "", TrelloTracker.defaultAddress, .invalidToken),
    (key, "acme\"token", TrelloTracker.defaultAddress, .invalidToken),
    (key, token, "http://acme.example", .invalidSiteAddress),
    (key, token, "", .invalidSiteAddress),
    ("", token, "http://acme.example", .invalidKey),
])
func `a Trello account with a wrong key, token or address is refused, with no item and no account`(
    key: String, token: String, address: String, error: TrackerAccountError,
) throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    let roster = TrackerAccountRoster(context: ModelContext(container), secrets: secrets)

    #expect(throws: error) { try roster.addTrello(key: key, token: token, address: address, displayName: "") }

    #expect(secrets.log.isEmpty)
    #expect(try accounts(in: container).isEmpty)
}

@MainActor
@Test func `an Add in a cancelled task keeps no item and adds no account`() async throws {
    let container = try ModelStore.inMemory()
    let secrets = RecordingSecrets()
    // On the main actor too, so it cannot start before it is cancelled.
    let add = Task { @MainActor in
        _ = try TrackerAccountRoster(context: ModelContext(container), secrets: secrets).addTrello(
            key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "Personal Trello",
        )
    }
    add.cancel()

    await #expect(throws: CancellationError.self) { try await add.value }

    #expect(secrets.log.isEmpty)
    #expect(try accounts(in: container).isEmpty)
}

@Test func `a store that refuses to save leaves neither the Trello account nor its item`() throws {
    try withTemporaryFolder { folder in
        // A store made on disk, then opened again read-only, so every save fails.
        _ = try ModelStore.onDisk(in: folder.url)
        let schema = ModelStore.schema
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(
            schema: schema, url: folder.url.appending(path: ModelStore.fileName), allowsSave: false,
            cloudKitDatabase: .none,
        ))
        let context = ModelContext(container)
        let secrets = RecordingSecrets()
        let roster = TrackerAccountRoster(context: context, secrets: secrets)

        #expect(throws: (any Error).self) {
            try roster.addTrello(key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "")
        }

        let item = try #require(secrets.log.first.map { String($0.dropFirst("save ".count)) })
        #expect(secrets.log == ["save \(item)", "remove \(item)"])
        #expect(secrets.secret(for: item) == nil)
        #expect(try context.fetch(FetchDescriptor<TrackerAccount>()).isEmpty)
        #expect(try accounts(in: container).isEmpty)
    }
}

@Test func `a Keychain that refuses the Trello sign-in leaves no account behind`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let roster = TrackerAccountRoster(context: context, secrets: RecordingSecrets(refusesSave: true))

    #expect(throws: RecordingSecrets.Refusal.self) {
        try roster.addTrello(key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "")
    }

    #expect(try context.fetch(FetchDescriptor<TrackerAccount>()).isEmpty)
    #expect(try accounts(in: container).isEmpty)
}

// MARK: - The account's tracker

@Test func `a Trello account's tracker reads its sign-in and board, and goes to a given stand-in`() async throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: InMemorySecrets())
    let account = try roster.addTrello(key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "")
    let standIn = TrelloStandInTransport()

    let tracker = try roster.tracker(
        for: account, scope: acmeWebBoard, trelloAddress: "http://127.0.0.1:8123", transport: standIn,
        clock: SkippingClock(),
    )

    #expect(tracker is TrelloTracker)
    #expect(!tracker.capabilities.contains(.keepTime))
    #expect(try await tracker.issue(for: "#44")?.title == "Checkout redirect loops")
    #expect(standIn.paths == ["/1/boards/\(acmeWebBoard)/cards"])
    #expect(standIn.requests.first?.url?.scheme == "http")
    #expect(standIn.requests.first?.url?.host() == "127.0.0.1")
    #expect(standIn.requests.first?.url?.port == 8123)
    #expect(standIn.requests.first?.value(forHTTPHeaderField: "Authorization") == """
    OAuth oauth_consumer_key="acmesamplekey", oauth_token="acmesampletoken"
    """)
}

@Test func `without a scope the Trello account's tracker is on no board`() async throws {
    let (roster, account) = try trelloAccount(kept: keptSignIn)
    let standIn = TrelloStandInTransport()

    let tracker = try roster.tracker(for: account, scope: nil, transport: standIn, clock: SkippingClock())

    #expect(try await tracker.issue(for: "#44") == nil)
    #expect(try await tracker.myIssues().count == 3)
    #expect(standIn.paths == ["/1/members/me/cards"])
}

@Test(arguments: [nil, "acmesamplekey:acmesampletoken", "not json", #"{"key":"acmesamplekey"}"#, "{}"] as [String?])
func `a Trello account whose item is missing or unreadable has no sign-in`(kept: String?) throws {
    let (roster, account) = try trelloAccount(kept: kept)
    let standIn = TrelloStandInTransport()

    #expect(throws: TrackerAccountError.signInMissing) {
        try roster.tracker(for: account, scope: nil, transport: standIn, clock: SkippingClock())
    }
    #expect(standIn.requests.isEmpty)
}

@Test(arguments: [
    #"{"key":"acme key","token":"acmesampletoken"}"#, #"{"key":"acmesamplekey","token":"acme\"token"}"#,
    #"{"key":"","token":"acmesampletoken"}"#, #"{"key":"acmesamplekey","token":"acme\r\nX-Other: 1"}"#,
    #"{"key":"acmesamplekey","token":"\#(String(repeating: "a", count: 257))"}"#,
])
func `a Trello item changed outside the app is as good as none, and nothing is sent with it`(kept: String) throws {
    let (roster, account) = try trelloAccount(kept: kept)
    let standIn = TrelloStandInTransport()

    #expect(throws: TrackerAccountError.signInMissing) {
        try roster.tracker(for: account, scope: acmeWebBoard, transport: standIn, clock: SkippingClock())
    }
    #expect(standIn.requests.isEmpty)
}

@Test func `a Keychain that refuses to read gives its own error, not a missing sign-in`() throws {
    let roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: RefusingSecrets())
    let account = TrackerAccount(kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Trello")

    #expect(throws: SecretStoreError.keychain(-25293)) {
        try roster.tracker(for: account, scope: nil, transport: TrelloStandInTransport(), clock: SkippingClock())
    }
}

@Test(arguments: ["http://acme.example", "http://192.168.1.10:8123", ""])
func `a Trello stand-in at an address that would send the token in the clear gets no tracker`(address: String) throws {
    let (roster, account) = try trelloAccount(kept: keptSignIn)
    let standIn = TrelloStandInTransport()

    #expect(throws: TrackerAccountError.invalidSiteAddress) {
        try roster.tracker(
            for: account, scope: nil, trelloAddress: address, transport: standIn, clock: SkippingClock(),
        )
    }
    #expect(standIn.requests.isEmpty)
}

@Test(arguments: [
    "https://globex.example", "http://acme.example", "http://192.168.1.10:8123", "http://127.0.0.1:8123", "",
])
func `a Trello account stored with another address still talks only to Trello's API`(address: String) async throws {
    let (roster, account) = try trelloAccount(kept: keptSignIn, address: address)
    let standIn = TrelloStandInTransport()

    let tracker = try roster.tracker(for: account, scope: nil, transport: standIn, clock: SkippingClock())
    try await tracker.checkSignIn()
    _ = try await tracker.myIssues()

    let addresses = standIn.requests.map { "\($0.url?.scheme ?? "")://\($0.url?.host() ?? "")" }
    #expect(addresses == ["https://api.trello.com", "https://api.trello.com"])
    #expect(standIn.requests.allSatisfy { $0.url?.port == nil })
}

// MARK: - Removing

@Test func `removing a Trello account deletes its item, and takes it and its board off its projects`() throws {
    let container = try ModelStore.inMemory()
    let context = ModelContext(container)
    let secrets = InMemorySecrets()
    let roster = TrackerAccountRoster(context: context, secrets: secrets)
    let trello = try roster.addTrello(key: key, token: token, address: TrelloTracker.defaultAddress, displayName: "")
    let jira = try roster.addJira(
        siteAddress: "https://acme.example", email: acmeSignIn.email, token: acmeSignIn.token, displayName: "Acme Jira",
    )
    let personal = Workspace(name: "Personal", color: .ochre)
    let acme = Workspace(name: "Acme", color: .teal)
    for (name, workspace, account, scope) in [
        ("Side project", personal, trello, acmeWebBoard), ("Reading", personal, trello, globexCMSBoard),
        ("Web shop", acme, jira, "ACM"),
    ] {
        let project = Project(name: name, workspace: workspace)
        context.insert(project)
        project.useTracker(account)
        project.trackerScope = scope
    }
    try context.save()

    try roster.remove(trello)

    let projects = try ModelContext(container).fetch(FetchDescriptor<Project>())
    let shown = Dictionary(uniqueKeysWithValues: projects.map {
        ($0.name, [$0.trackerAccount?.displayName, $0.trackerScope])
    })
    #expect(shown == ["Side project": [nil, nil], "Reading": [nil, nil], "Web shop": ["Acme Jira", "ACM"]])
    #expect(secrets.secret(for: trello.keychainItemID) == nil)
    #expect(secrets.secret(for: jira.keychainItemID) != nil)
    #expect(try accounts(in: container).map(\.displayName) == ["Acme Jira"])
}

// MARK: - The kinds

@Test func `a kind with accounts is named by its brand, own tasks by none, and only Jira's scope ids are known`() {
    #expect(TrackerKind.allCases.map(\.name) == ["Jira", "Trello", "Tasks app", ""])
    #expect(TrackerKind.allCases.map(\.hasReadableScopeIDs) == [true, false, false, false])
}

// MARK: - The sample trackers

@Test func `the sample Trello tracker serves its boards and cards with no network, and keeps no time`() async throws {
    let tracker = SampleData.tracker(for: .trello)

    try await tracker.checkSignIn()
    #expect(tracker.capabilities == [.listMyIssues, .search, .lookUp, .linkTime, .listScopes])
    #expect(try await tracker.scopes() == SampleData.trelloBoards)
    #expect(try await tracker.scopes().map(\.name) == ["Reading list", "Side project"])
    #expect(try await tracker.myIssues() == SampleData.trelloCards)
    #expect(try await tracker.search("landing").map(\.key) == ["#12"])
    #expect(try await tracker.issue(for: "#14")?.title == "Write the onboarding notes")
    #expect(try await tracker.issue(for: "https://trello.com/c/SmpLe012")?.key == "#12")
    #expect(try await tracker.issue(for: "ACM-412") == nil)
}

@Test func `the sample Jira tracker serves Acme's projects and issues, and keeps time`() async throws {
    let tracker = SampleData.tracker(for: .jira)

    try await tracker.checkSignIn()
    #expect(tracker.capabilities == [.listMyIssues, .search, .lookUp, .linkTime, .keepTime, .listScopes])
    #expect(try await tracker.scopes() == SampleData.trackerScopes)
    #expect(try await tracker.myIssues() == SampleData.issues)
}
