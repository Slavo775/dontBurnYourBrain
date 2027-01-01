@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #138: the owner refused the Keychain's prompt for a tracker's sign-in.
// Whether an account keeps time comes from its kind, so the review never
// reads a sign-in to show itself, and one press of Send reads a refused
// account once, however many rows it has. The sign-ins are made up.

/// A sender over `desk` that makes each account's tracker as the app does,
/// through the roster, from the sign-ins `secrets` keep, read through
/// ``RememberedSecrets`` as the app reads the Keychain. Requests go to
/// `site`, which never reaches the network.
@MainActor
private func sender(
    _ desk: ReviewDesk, reading secrets: CountingSecrets, site: FakeJira = FakeJira(),
) -> WorklogSender {
    let roster = TrackerAccountRoster(context: desk.context, secrets: RememberedSecrets(secrets))
    return WorklogSender(context: desk.context, timeZone: prague.timeZone) {
        try roster.tracker(for: $0, scope: nil, transport: site, clock: SkippingClock())
    }
}

/// A store that refuses every read of Acme's Jira sign-in, as a denied prompt does.
private func refusing(_ desk: ReviewDesk) -> CountingSecrets {
    let secrets = CountingSecrets()
    secrets.refuse(desk.issues.jira.keychainItemID)
    return secrets
}

@MainActor
@Test func `getting a day ready reads a refused account once, however many rows it has`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 180, on: issue398)
    let secrets = refusing(desk)
    let sender = sender(desk, reading: secrets)

    let steps = try await sender.prepare(desk.review())

    #expect(steps.isEmpty)
    #expect(secrets.reads == [desk.issues.jira.keychainItemID])
    #expect(try desk.pushLines() == [
        "ACM-398 - 0/0 keychainRefused", "ACM-412 - 0/0 keychainRefused", "ACM-415 - 0/0 keychainRefused",
    ])
    let states = try stateLines(desk.review())
    #expect(states == [
        "ACM-398 failed(keychainRefused) add", "ACM-412 failed(keychainRefused) add",
        "ACM-415 failed(keychainRefused) add",
    ])

    // Each press asks again, once.
    _ = try await sender.prepare(desk.review())
    #expect(secrets.reads.count == 2)
}

@MainActor
@Test func `a lost add, a sent row and a new row of a refused account share the one read`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 180, on: issue398)
    try desk.sentPush("ACM-412", id: nil, minutes: 60, isUnknown: true)
    try desk.sentPush("ACM-415", id: "20001", minutes: 30)
    let secrets = refusing(desk)

    let steps = try await sender(desk, reading: secrets).prepare(desk.review())

    #expect(steps.isEmpty)
    #expect(secrets.reads.count == 1)
    // The lost add stays unknown: the refusal proves nothing about it.
    #expect(try desk.pushLines() == [
        "ACM-398 - 0/0 keychainRefused", "ACM-412 ? 60/60 keychainRefused", "ACM-415 20001 30/30 keychainRefused",
    ])
}

@MainActor
@Test func `one send reads a refused account once, and a refused add is known not to have gone out`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 180, on: issue398)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    #expect(steps.map(\.action) == [.add, .add, .add])
    let secrets = refusing(desk)

    // He denied the prompt between the sheet and Send.
    try await sender(desk, reading: secrets).send(steps) { sentTime }

    #expect(secrets.reads.count == 1)
    #expect(try desk.pushLines() == [
        "ACM-398 - 60/60 keychainRefused", "ACM-412 - 60/60 keychainRefused", "ACM-415 - 60/60 keychainRefused",
    ])

    // So the next Send looks for no worklog that cannot exist, and adds each row once.
    try await desk.sendDay(through: tracker)
    #expect(tracker.calls("match").isEmpty)
    #expect(tracker.calls("add") == ["add ACM-398 3600", "add ACM-412 3600", "add ACM-415 3600"])
    let sent = try desk.pushLines()
    #expect(sent == ["ACM-398 30001 60/60 -", "ACM-412 30002 60/60 -", "ACM-415 30003 60/60 -"])
}

@MainActor
@Test func `a changed address sends nothing, and its add is known not to have gone out`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    #expect(steps.map(\.action) == [.add])
    try desk.entry(60, 120, on: issue415)
    try desk.sentPush("ACM-415", id: nil, minutes: 60, isUnknown: true)
    let secrets = CountingSecrets()
    let kept = try String(bytes: JSONEncoder().encode(acmeSignIn), encoding: .utf8)
    secrets.put(kept, for: desk.issues.jira.keychainItemID)
    desk.issues.jira.baseAddress = "https://globex.example"
    let site = FakeJira()
    let sender = sender(desk, reading: secrets, site: site)

    try await sender.send(steps) { sentTime }
    _ = try await sender.prepare(desk.review())

    #expect(site.requests.isEmpty)
    // The add of this send never went out. The one lost before stays unknown: the mismatch proves nothing about it.
    #expect(try desk.pushLines() == ["ACM-412 - 60/60 siteMismatch", "ACM-415 ? 60/60 siteMismatch"])

    // So once the address is right, only the lost one is looked for.
    desk.issues.jira.baseAddress = "https://acme.example"
    try await desk.sendDay(through: tracker)
    #expect(tracker.calls("match") == ["match ACM-415 3600"])
    #expect(tracker.calls("add ACM-412") == ["add ACM-412 3600"])
}

@MainActor
@Test func `once he allows the read, the next press reads the sign-in and asks the site`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 60, on: issue412)
    let secrets = refusing(desk)
    let kept = try String(bytes: JSONEncoder().encode(acmeSignIn), encoding: .utf8)
    secrets.put(kept, for: desk.issues.jira.keychainItemID)
    let site = FakeJira()
    let sender = sender(desk, reading: secrets, site: site)
    _ = try await sender.prepare(desk.review())
    #expect(try desk.pushLines() == ["ACM-412 - 0/0 keychainRefused"])
    #expect(site.requests.isEmpty)

    secrets.refuse(desk.issues.jira.keychainItemID, false)
    _ = try await sender.prepare(desk.review())

    // The adapter was made, and its lookup went to the site, which this stand-in does not answer.
    #expect(secrets.reads.count == 2)
    #expect(site.requests.count == 1)
    let lines = try desk.pushLines()
    #expect(lines == ["ACM-412 - 0/0 unreachable"])
}

@MainActor
@Test func `with no tracker connected, getting a day ready reads no sign-in`() async throws {
    let desk = try ReviewDesk()
    desk.webShop.trackerAccount = nil
    try desk.entry(0, 60, on: issue412)
    let secrets = CountingSecrets()

    let review = try desk.review()
    let steps = try await sender(desk, reading: secrets).prepare(review)

    #expect(review.rows.isEmpty)
    #expect(steps.isEmpty)
    #expect(secrets.reads.isEmpty)
}

@Test(arguments: TrackerKind.allCases)
func `a kind can do what its adapter and its sample tracker can, so asking needs no sign-in`(kind: TrackerKind) throws {
    let adapter: any IssueTracking = switch kind {
    case .jira:
        try JiraTracker(
            site: #require(acmeSite), signIn: acmeSignIn, scope: nil, transport: FakeJira(), clock: SkippingClock(),
        )
    case .trello:
        try TrelloTracker(
            address: TrelloTracker.defaultAddress, signIn: TrelloSignIn(key: "acmekey1", token: "acmetoken1"),
            board: nil, transport: FakeJira(), clock: SkippingClock(),
        )
    case .tasksApp:
        try StandInTasksApp().tracker()
    case .ownTasks:
        OwnTaskTracker(tasks: [])
    }

    #expect(kind.capabilities == adapter.capabilities)
    #expect(kind.capabilities == SampleData.tracker(for: kind).capabilities)
    #expect(kind.capabilities.contains(.keepTime) == [.jira, .tasksApp].contains(kind))
}
