@testable import DontBurnCore
import Foundation
import Testing

// MARK: - Lookup

@Test(arguments: ["#44", "44", " #44\n", "#0044"])
func `a number finds the card on the board by its number`(reference: String) async throws {
    let standIn = TrelloStandInTransport()

    let issue = try await standIn.tracker(board: acmeWebBoard).issue(for: reference)

    #expect(standIn.paths == ["/1/boards/\(acmeWebBoard)/cards"])
    #expect(standIn.requests.first?.query == ["fields": "idShort,name,shortLink,idBoard,closed"])
    #expect(issue == DontBurnCore.Issue(
        trackerKind: .trello, key: "#44", title: "Checkout redirect loops",
        webAddress: URL(string: "https://trello.com/c/AcmeWb44"),
    ))
}

@Test func `a number finds the card only on the project's own board`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: globexCMSBoard).issue(for: "#7")?.title == "Import the old articles")
    #expect(try await standIn.tracker(board: globexCMSBoard).issue(for: "#44") == nil)
    #expect(try await standIn.tracker(board: acmeWebBoard).issue(for: "#7") == nil)
}

@Test(arguments: ["#44", "44", "#7"])
func `without a board a number finds nothing and sends nothing`(reference: String) async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker().issue(for: reference) == nil)
    #expect(standIn.requests.isEmpty)
}

@Test(arguments: ["../members/me", "60a0000000000000000000/1", "", String(repeating: "a", count: 65)])
func `a board id that is not plain letters and digits counts as no board`(board: String) async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: board).issue(for: "#44") == nil)
    #expect(try await standIn.tracker(board: board).myIssues().map(\.key) == ["#44", "#45", "#7"])
    #expect(standIn.paths == ["/1/members/me/cards"])
}

@Test func `a board Trello does not know finds nothing`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: "60a000000000000000000099").issue(for: "#44") == nil)
    #expect(standIn.paths == ["/1/boards/60a000000000000000000099/cards"])
}

@Test(arguments: [
    "AcmeWb44", " AcmeWb44 ", "https://trello.com/c/AcmeWb44",
    "https://trello.com/c/AcmeWb44/44-checkout-redirect-loops",
    "HTTPS://Trello.com/c/AcmeWb44/44", "https://trello.com/c/AcmeWb44?filter=all#comment",
])
func `a short link, alone or in a card's address on trello.com, finds the card`(reference: String) async throws {
    let standIn = TrelloStandInTransport()

    let issue = try await standIn.tracker().issue(for: reference)

    #expect(standIn.paths == ["/1/cards/AcmeWb44"])
    #expect(issue?.key == "#44")
    #expect(issue?.webAddress?.absoluteString == "https://trello.com/c/AcmeWb44")
}

@Test func `a short link finds a card on another board than the project's`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: acmeWebBoard).issue(for: "GlxCms07")?.key == "#7")
}

@Test func `a short link Trello does not know finds nothing`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker().issue(for: "AcmeWb99") == nil)
    #expect(standIn.paths == ["/1/cards/AcmeWb99"])
}

@Test(arguments: [
    "https://example.com/c/AcmeWb44", "https://trello.com.example/c/AcmeWb44", "https://api.trello.com/c/AcmeWb44",
    "http://trello.com/c/AcmeWb44", "https://sample:@trello.com/c/AcmeWb44", "https://trello.com:8443/c/AcmeWb44",
    "https://trello.com/b/AcmeWb44/acme-web", "https://trello.com/c/AcmeWb4", "https://trello.com/c/",
    "trello.com/c/AcmeWb44", "Checkout redirect loops", "", "#", "#-4", "#4.5", "#12345678", "AcmeWb4", "AcmeWb444",
    "Acme-b44", "#44 " + String(repeating: " ", count: 10) + "#45",
])
func `anything else finds nothing and sends nothing`(reference: String) async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: acmeWebBoard).issue(for: reference) == nil)
    #expect(standIn.requests.isEmpty)
}

@Test func `a reference longer than 2048 characters is not read at all`() {
    let address = "https://trello.com/c/AcmeWb44/"
    let longest = address + String(repeating: "a", count: TrelloReference.maximumLength - address.utf8.count)

    #expect(TrelloReference(longest) == .shortLink("AcmeWb44"))
    #expect(TrelloReference(longest + "a") == nil)
}

@Test func `a number has one to seven digits`() {
    #expect(TrelloReference("#1") == .number(1))
    #expect(TrelloReference("9999999") == .number(9_999_999))
    #expect(TrelloReference("#99999999") == nil)
    #expect(TrelloReference("#٤٤") == nil)
}

// MARK: - Errors

@Test(arguments: [
    (401, IssueTrackerError.signInRefused), (400, .unexpectedResponse), (403, .unexpectedResponse),
    (404, .unexpectedResponse), (500, .unexpectedResponse), (302, .unexpectedResponse),
])
func `an error status is an error in plain words, for every call`(status: Int, error: IssueTrackerError) async throws {
    let standIn = TrelloStandInTransport(body: "{}", status: status)
    let tracker = try standIn.tracker(board: acmeWebBoard)

    await #expect(throws: error) { try await tracker.myIssues() }
    await #expect(throws: error) { try await tracker.search("checkout") }
    await #expect(throws: error) { try await tracker.scopes() }
    await #expect(throws: error) { try await tracker.memberName() }
    // Only a 429 is tried again.
    #expect(standIn.requests.count == 4)
}

@Test(arguments: [(401, IssueTrackerError.signInRefused), (500, .unexpectedResponse)])
func `a lookup that fails is an error, not a card that is missing`(status: Int, error: IssueTrackerError) async throws {
    let tracker = try TrelloStandInTransport(body: "{}", status: status).tracker(board: acmeWebBoard)

    await #expect(throws: error) { try await tracker.issue(for: "#44") }
    await #expect(throws: error) { try await tracker.issue(for: "AcmeWb44") }
}

@Test(arguments: [400, 404])
func `a lookup Trello answers with 400 or 404 finds nothing`(status: Int) async throws {
    let tracker = try TrelloStandInTransport(body: "{}", status: status).tracker(board: acmeWebBoard)

    #expect(try await tracker.issue(for: "#44") == nil)
    #expect(try await tracker.issue(for: "AcmeWb44") == nil)
}

@Test(arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotConnectToHost, .secureConnectionFailed])
func `a transport failure means Trello can't be reached`(code: URLError.Code) async throws {
    let tracker = try TrelloStandInTransport { _ in throw URLError(code) }.tracker()

    await #expect(throws: IssueTrackerError.unreachable) { try await tracker.memberName() }
    await #expect(throws: IssueTrackerError.unreachable) { try await tracker.issue(for: "AcmeWb44") }
}

@Test func `a cancelled request is a cancellation, not a failure to reach Trello`() async throws {
    let tracker = try TrelloStandInTransport { _ in throw URLError(.cancelled) }.tracker()

    await #expect(throws: CancellationError.self) { try await tracker.memberName() }
}

@Test func `an answer up to 4 MB is read, and a larger one is refused`() async throws {
    let limit = TrelloTracker.responseLimit
    #expect(limit == 4 * 1024 * 1024)
    // An empty list, padded with spaces to the limit.
    let largest = "[" + String(repeating: " ", count: limit - 2) + "]"
    let standIn = TrelloStandInTransport(body: largest)

    #expect(try await standIn.tracker().myIssues().isEmpty)
    #expect(standIn.limits == [limit])
    await #expect(throws: IssueTrackerError.unexpectedResponse) {
        try await TrelloStandInTransport(body: largest + " ").tracker().myIssues()
    }
}

@Test func `every call asks the transport to stop reading at 4 MB`() async throws {
    let standIn = TrelloStandInTransport()
    let tracker = try standIn.tracker(board: acmeWebBoard)

    _ = try await tracker.memberName()
    _ = try await tracker.scopes()
    _ = try await tracker.myIssues()
    _ = try await tracker.search("checkout")
    _ = try await tracker.issue(for: "#44")
    _ = try await tracker.issue(for: "AcmeWb44")

    #expect(standIn.limits == Array(repeating: 4 << 20, count: 6))
}

@Test(arguments: ["", "not json", "{}", #"{"cards": []}"#, "null"])
func `a listing that is not a list is an unexpected answer`(body: String) async throws {
    let tracker = try TrelloStandInTransport(body: body).tracker()

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.myIssues() }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.scopes() }
}

// MARK: - 429

private let memberPath = "/1/members/me"
private let member = #"{"fullName": "Sample User", "username": "sampleuser"}"#

@Test func `a 429 from Trello is tried again after 2 and 4 seconds, without really waiting`() async throws {
    let fake = FakeJira([memberPath: [.tooMany, .tooMany, .ok(member)]])
    let clock = SkippingClock()
    let tracker = try TrelloTracker(
        address: TrelloTracker.defaultAddress, signIn: sampleTrelloSignIn, board: nil, transport: fake, clock: clock,
    )

    #expect(try await tracker.memberName() == "Sample User")
    #expect(fake.paths == [memberPath, memberPath, memberPath])
    #expect(clock.sleeps == [.seconds(2), .seconds(4)])
}

@Test func `a Trello that keeps answering 429 is busy after three retries, for every call`() async throws {
    let paths = [
        "/1/members/me/cards", "/1/search", "/1/members/me/boards", memberPath, "/1/boards/\(acmeWebBoard)/cards",
        "/1/cards/AcmeWb44",
    ]
    let fake = FakeJira(Dictionary(uniqueKeysWithValues: paths.map { ($0, [JiraAnswer.tooMany]) }))
    let clock = SkippingClock()
    let tracker = try TrelloTracker(
        address: TrelloTracker.defaultAddress, signIn: sampleTrelloSignIn, board: acmeWebBoard, transport: fake,
        clock: clock,
    )

    await #expect(throws: IssueTrackerError.busy) { try await tracker.myIssues() }
    await #expect(throws: IssueTrackerError.busy) { try await tracker.search("checkout") }
    await #expect(throws: IssueTrackerError.busy) { try await tracker.scopes() }
    await #expect(throws: IssueTrackerError.busy) { try await tracker.checkSignIn() }
    await #expect(throws: IssueTrackerError.busy) { try await tracker.issue(for: "#44") }
    await #expect(throws: IssueTrackerError.busy) { try await tracker.issue(for: "AcmeWb44") }

    #expect(fake.paths == paths.flatMap { Array(repeating: $0, count: 4) })
    #expect(clock.sleeps == Array(repeating: [Duration.seconds(2), .seconds(4), .seconds(8)], count: 6).flatMap(\.self))
}

@Test func `a Retry-After from Trello is waited for, and one longer than 10 seconds is busy at once`() async throws {
    let patient = FakeJira([memberPath: [JiraAnswer(429, "", headers: ["Retry-After": "5"]), .ok(member)]])
    let impatient = FakeJira([memberPath: [JiraAnswer(429, "", headers: ["Retry-After": "3600"])]])
    let waited = SkippingClock()
    let refused = SkippingClock()

    let first = try TrelloTracker(
        address: TrelloTracker.defaultAddress, signIn: sampleTrelloSignIn, board: nil, transport: patient,
        clock: waited,
    )
    let second = try TrelloTracker(
        address: TrelloTracker.defaultAddress, signIn: sampleTrelloSignIn, board: nil, transport: impatient,
        clock: refused,
    )

    #expect(try await first.memberName() == "Sample User")
    #expect(waited.sleeps == [.seconds(5)])
    await #expect(throws: IssueTrackerError.busy) { try await second.memberName() }
    #expect(impatient.requests.count == 1)
    #expect(refused.sleeps.isEmpty)
}

// MARK: - Where the sign-in may go

@Test(arguments: [
    ("https://api.trello.com", "https://api.trello.com/1/"), ("https://api.trello.com/1/", "https://api.trello.com/1/"),
    ("http://127.0.0.1:8123", "http://127.0.0.1:8123/1/"), ("http://localhost:8123", "http://localhost:8123/1/"),
    ("http://127.0.0.1", "http://127.0.0.1/1/"), ("http://[::1]:8123", "http://[::1]:8123/1/"),
])
func `the adapter reaches Trello over https, or plain http only on this Mac`(
    address: String, sent: String,
) async throws {
    let standIn = TrelloStandInTransport()

    _ = try await standIn.tracker(address: address).memberName()

    #expect(standIn.requests.first?.url?.absoluteString.hasPrefix(sent) == true)
    #expect(standIn.paths == ["/1/members/me"])
}

@Test(arguments: [
    "http://api.trello.com", "http://192.168.1.10:8123", "http://acme.example", "http://127.0.0.2",
    "ftp://api.trello.com", "file:///tmp/trello", "", "not an address", "https://sample:@api.trello.com",
])
func `any other address is refused before anything is sent`(address: String) {
    let standIn = TrelloStandInTransport()

    #expect(throws: TrackerAccountError.invalidSiteAddress) { try standIn.tracker(address: address) }
    #expect(standIn.requests.isEmpty)
}

@Test func `a stand-in on this Mac gets the same paths as Trello`() async throws {
    let standIn = TrelloStandInTransport()
    let tracker = try standIn.tracker(board: acmeWebBoard, address: "http://127.0.0.1:8123")

    #expect(try await tracker.issue(for: "#45")?.title == "Order history shows the wrong currency")
    #expect(standIn.requests.first?.url?.absoluteString.hasPrefix("http://127.0.0.1:8123/1/boards/") == true)
}
