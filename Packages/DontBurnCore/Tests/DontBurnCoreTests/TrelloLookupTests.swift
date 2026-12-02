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
    (401, IssueTrackerError.unauthorized), (429, .rateLimited), (400, .unexpectedResponse),
    (403, .unexpectedResponse), (404, .unexpectedResponse), (500, .unexpectedResponse), (302, .unexpectedResponse),
])
func `an error status is an error in plain words, for every call`(status: Int, error: IssueTrackerError) async throws {
    let standIn = TrelloStandInTransport(body: "{}", status: status)
    let tracker = try standIn.tracker(board: acmeWebBoard)

    await #expect(throws: error) { try await tracker.myIssues() }
    await #expect(throws: error) { try await tracker.search("checkout") }
    await #expect(throws: error) { try await tracker.places() }
    await #expect(throws: error) { try await tracker.accountName() }
    // Nothing is retried.
    #expect(standIn.requests.count == 4)
}

@Test(arguments: [(401, IssueTrackerError.unauthorized), (429, .rateLimited), (500, .unexpectedResponse)])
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

    await #expect(throws: IssueTrackerError.unreachable) { try await tracker.accountName() }
    await #expect(throws: IssueTrackerError.unreachable) { try await tracker.issue(for: "AcmeWb44") }
}

@Test func `a cancelled request is a cancellation, not a failure to reach Trello`() async throws {
    let tracker = try TrelloStandInTransport { _ in throw URLError(.cancelled) }.tracker()

    await #expect(throws: CancellationError.self) { try await tracker.accountName() }
}

@Test func `an answer up to 4 MB is read, and a larger one is refused`() async throws {
    let limit = TrelloTracker.maximumResponseSize
    #expect(limit == 4 * 1024 * 1024)
    // An empty list, padded with spaces to the limit.
    let largest = "[" + String(repeating: " ", count: limit - 2) + "]"

    #expect(try await TrelloStandInTransport(body: largest).tracker().myIssues().isEmpty)
    await #expect(throws: IssueTrackerError.unexpectedResponse) {
        try await TrelloStandInTransport(body: largest + " ").tracker().myIssues()
    }
}

@Test(arguments: ["", "not json", "{}", #"{"cards": []}"#, "null"])
func `a listing that is not a list is an unexpected answer`(body: String) async throws {
    let tracker = try TrelloStandInTransport(body: body).tracker()

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.myIssues() }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.places() }
}

// MARK: - Where the secret may go

@Test(arguments: ["https://api.trello.com", "http://127.0.0.1:8123", "http://localhost:8123", "http://127.0.0.1"])
func `the adapter reaches Trello over https, or plain http only on this Mac`(address: String) throws {
    let standIn = TrelloStandInTransport()

    _ = try TrelloTracker(address: address, credentials: sampleCredentials, transport: standIn.transport)
}

@Test(arguments: [
    "http://api.trello.com", "http://192.168.1.10:8123", "http://acme.example", "http://127.0.0.2",
    "ftp://api.trello.com", "file:///tmp/trello", "api.trello.com", "", "not an address",
])
func `any other address is refused before anything is sent`(address: String) {
    let standIn = TrelloStandInTransport()

    #expect(throws: IssueTrackerError.unavailable) {
        try TrelloTracker(address: address, credentials: sampleCredentials, transport: standIn.transport)
    }
    #expect(standIn.requests.isEmpty)
}

@Test func `a stand-in on this Mac gets the same paths as Trello`() async throws {
    let standIn = TrelloStandInTransport()
    let tracker = try TrelloTracker(
        address: "http://127.0.0.1:8123", credentials: sampleCredentials, board: acmeWebBoard,
        transport: standIn.transport,
    )

    #expect(try await tracker.issue(for: "#45")?.title == "Order history shows the wrong currency")
    #expect(standIn.requests.first?.url?.absoluteString.hasPrefix("http://127.0.0.1:8123/1/boards/") == true)
}
