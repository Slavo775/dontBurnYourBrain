@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// A store that refuses every read, as a Keychain that says no does.
private struct RefusingSecrets: SecretStoring {
    func secret(for _: String) throws -> String? {
        throw SecretStoreError.keychain(-25293)
    }

    func save(_: String, for _: String) throws {}
    func removeSecret(for _: String) throws {}
}

private let trelloConnection = TrackerConnection(
    kind: .trello, address: TrelloTracker.defaultAddress, secretReference: "acme-trello",
)

// MARK: - Making an account's adapter

@Test func `a Trello account with its secret gets a Trello adapter on its board`() async throws {
    let secrets = InMemorySecrets()
    secrets.save(sampleCredentials.secret, for: "acme-trello")
    let standIn = TrelloStandInTransport()

    let tracker = try await trelloConnection.tracker(
        scope: acmeWebBoard, secrets: secrets, transport: standIn.transport,
    )

    #expect(tracker is TrelloTracker)
    #expect(!tracker.capabilities.contains(.keepTime))
    #expect(try await tracker.issue(for: "#44")?.title == "Checkout redirect loops")
    #expect(standIn.paths == ["/1/boards/\(acmeWebBoard)/cards"])
    #expect(standIn.requests.first?.value(forHTTPHeaderField: "Authorization")?.contains("acmesampletoken") == true)
}

@Test func `without a scope the adapter is on no board`() async throws {
    let secrets = InMemorySecrets()
    secrets.save(sampleCredentials.secret, for: "acme-trello")
    let standIn = TrelloStandInTransport()

    let tracker = try await trelloConnection.tracker(scope: nil, secrets: secrets, transport: standIn.transport)

    #expect(try await tracker.issue(for: "#44") == nil)
    #expect(try await tracker.myIssues().count == 3)
    #expect(standIn.paths == ["/1/members/me/cards"])
}

@Test func `a missing secret, or one that cannot be read, is a missing secret`() async {
    let unrelated = InMemorySecrets()
    unrelated.save(sampleCredentials.secret, for: "globex-trello")
    let notCredentials = InMemorySecrets()
    notCredentials.save("acme sample value", for: "acme-trello")

    for secrets: any SecretStoring in [InMemorySecrets(), unrelated, notCredentials, RefusingSecrets()] {
        await #expect(throws: IssueTrackerError.missingSecret) {
            try await trelloConnection.tracker(scope: nil, secrets: secrets)
        }
    }
}

@Test func `a sample account is served as it is, with no secret and no network`() async throws {
    let standIn = TrelloStandInTransport()
    let sample = TrackerConnection(
        kind: .trello, address: TrelloTracker.defaultAddress, secretReference: "sample.personal-trello",
    )

    let tracker = try await sample.tracker(
        scope: nil, secrets: RefusingSecrets(), samples: SampleData.trackers, transport: standIn.transport,
    )

    #expect(try await tracker.accountName() == "Sample User")
    #expect(try await tracker.places() == SampleData.trelloBoards)
    #expect(try await tracker.myIssues() == SampleData.trelloCards)
    #expect(!tracker.capabilities.contains(.keepTime))
    #expect(standIn.requests.isEmpty)
}

@Test func `a Jira account has no adapter yet, even with its secret`() async {
    let secrets = InMemorySecrets()
    secrets.save("acme-sample-value", for: "acme-jira")
    let jira = TrackerConnection(kind: .jira, address: "https://acme.example", secretReference: "acme-jira")

    await #expect(throws: IssueTrackerError.unavailable) { try await jira.tracker(scope: "ACM", secrets: secrets) }
}

@Test func `a Trello account at an address that would send the token in the clear has no adapter`() async {
    let secrets = InMemorySecrets()
    secrets.save(sampleCredentials.secret, for: "acme-trello")
    let clear = TrackerConnection(kind: .trello, address: "http://acme.example", secretReference: "acme-trello")

    await #expect(throws: IssueTrackerError.unavailable) { try await clear.tracker(scope: nil, secrets: secrets) }
}

@Test func `an account's connection is its kind, address and Keychain item name`() {
    let account = TrackerAccount(kind: .trello, baseAddress: "http://127.0.0.1:8123", displayName: "Personal Trello")

    #expect(account.connection == TrackerConnection(
        kind: .trello, address: "http://127.0.0.1:8123", secretReference: account.keychainItemID,
    ))
}

@Test func `secrets are saved, read and removed off the main actor too`() async throws {
    let secrets = InMemorySecrets()

    try await secrets.saveOffMainActor(sampleCredentials.secret, for: "acme-trello")
    #expect(try await secrets.secretOffMainActor(for: "acme-trello") == sampleCredentials.secret)
    try await secrets.removeSecretOffMainActor(for: "acme-trello")
    #expect(try await secrets.secretOffMainActor(for: "acme-trello") == nil)
}

// MARK: - The kinds' names

@Test func `each kind names itself and its place, so no view compares kinds`() {
    #expect(TrackerKind.allCases.map(\.name) == ["Jira", "Trello"])
    #expect(TrackerKind.allCases.map(\.placeName) == ["Project", "Board"])
}

// MARK: - Removing an account and choosing another

/// Personal with Side project and Reading on Personal Trello, and Web shop on Acme Jira, in a store in memory.
private struct StoredTrackers {
    let context: ModelContext
    let container: ModelContainer
    let trello = TrackerAccount(
        kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Personal Trello",
    )
    let jira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let sideProject: Project
    let reading: Project
    let webShop: Project

    init() throws {
        container = try ModelStore.inMemory()
        context = ModelContext(container)
        let personal = Workspace(name: "Personal", color: .orange)
        let acme = Workspace(name: "Acme", color: .teal)
        sideProject = Project(name: "Side project", workspace: personal)
        reading = Project(name: "Reading", workspace: personal, sortOrder: 1)
        webShop = Project(name: "Web shop", workspace: acme)
        for (project, account, scope) in [
            (sideProject, trello, acmeWebBoard), (reading, trello, globexCMSBoard), (webShop, jira, "ACM"),
        ] {
            project.trackerAccount = account
            project.trackerScope = scope
        }
        let models: [any PersistentModel] = [personal, acme, trello, jira, sideProject, reading, webShop]
        for model in models {
            context.insert(model)
        }
        try context.save()
    }

    /// The projects as stored, read through a new context, by name: their account's name and their scope.
    func storedProjects() throws -> [String: [String?]] {
        let projects = try ModelContext(container).fetch(FetchDescriptor<Project>())
        return Dictionary(uniqueKeysWithValues: projects.map {
            ($0.name, [$0.trackerAccount?.displayName, $0.trackerScope])
        })
    }
}

@Test func `removing an account clears it and its board from its projects, and keeps the others`() throws {
    let stored = try StoredTrackers()

    try stored.trello.delete(from: stored.context)

    let accounts = try ModelContext(stored.container).fetch(FetchDescriptor<TrackerAccount>())
    #expect(accounts.map(\.displayName) == ["Acme Jira"])
    #expect(try stored.storedProjects() == [
        "Side project": [nil, nil], "Reading": [nil, nil], "Web shop": ["Acme Jira", "ACM"],
    ])
}

@Test func `removing the last account leaves no account and no scope anywhere`() throws {
    let stored = try StoredTrackers()

    try stored.trello.delete(from: stored.context)
    try stored.jira.delete(from: stored.context)

    #expect(try ModelContext(stored.container).fetch(FetchDescriptor<TrackerAccount>()).isEmpty)
    #expect(try stored.storedProjects().values.allSatisfy { $0 == [nil, nil] })
}

@Test func `choosing the same account keeps the project's board`() throws {
    let stored = try StoredTrackers()

    stored.sideProject.useTracker(stored.trello)

    #expect(stored.sideProject.trackerAccount === stored.trello)
    #expect(stored.sideProject.trackerScope == acmeWebBoard)
}

@Test func `choosing another account, or none, drops the board`() throws {
    let stored = try StoredTrackers()

    stored.sideProject.useTracker(stored.jira)
    #expect(stored.sideProject.trackerAccount === stored.jira)
    #expect(stored.sideProject.trackerScope == nil)

    stored.reading.useTracker(nil)
    #expect(stored.reading.trackerAccount == nil)
    #expect(stored.reading.trackerScope == nil)

    stored.reading.useTracker(stored.trello)
    #expect(stored.reading.trackerAccount === stored.trello)
    #expect(stored.reading.trackerScope == nil)
}

// MARK: - The sample trackers

@Test func `a sample tracker lists its places and names its user, whatever it can do`() async throws {
    for tracker in [SampleIssueTracker(), SampleIssueTracker(capabilities: [])] {
        #expect(try await tracker.places() == SampleData.places)
        #expect(try await tracker.accountName() == "Sample User")
    }
}

@Test func `a sample tracker serves the issues, places and user it was given`() async throws {
    let tracker = SampleIssueTracker(
        issues: SampleData.trelloCards, places: SampleData.trelloBoards, userName: "Personal sample",
    )

    #expect(try await tracker.myIssues() == SampleData.trelloCards)
    #expect(try await tracker.search("landing").map(\.key) == ["#12"])
    #expect(try await tracker.issue(for: "#14")?.title == "Write the onboarding notes")
    #expect(try await tracker.issue(for: "https://trello.com/c/SmpLe012")?.key == "#12")
    #expect(try await tracker.issue(for: "ACM-412") == nil)
    #expect(try await tracker.places().map(\.name) == ["Reading list", "Side project"])
    #expect(try await tracker.accountName() == "Personal sample")
}

@Test func `the sample Trello account keeps no time and the sample Jira account does`() {
    let jira = SampleData.trackers["sample.acme-jira"]
    let trello = SampleData.trackers["sample.personal-trello"]

    #expect(jira?.capabilities.contains(.keepTime) == true)
    #expect(trello?.capabilities == [.listMyIssues, .search, .lookUp, .linkTime])
}
