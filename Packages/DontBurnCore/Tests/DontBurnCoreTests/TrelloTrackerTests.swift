@testable import DontBurnCore
import Foundation
import Testing

private let cardFields = "idShort,name,shortLink,idBoard,closed"

// MARK: - Capabilities

@Test func `the Trello adapter lists, searches, looks up, lists boards and links time, but keeps none`() throws {
    let tracker: any IssueTracking = try TrelloStandInTransport().tracker()

    #expect(tracker.capabilities == [.listMyIssues, .search, .lookUp, .linkTime, .listScopes])
    #expect(!tracker.capabilities.contains(.keepTime))
}

@Test func `checking the sign-in asks Trello who the member is, and passes when it answers`() async throws {
    let standIn = TrelloStandInTransport()

    try await standIn.tracker().checkSignIn()

    #expect(standIn.paths == ["/1/members/me"])
    #expect(standIn.requests.first?.query == ["fields": "fullName,username"])
}

@Test func `checking the sign-in fails when Trello refuses the key or the token`() async throws {
    let tracker = try TrelloStandInTransport(body: "invalid token", status: 401).tracker()

    await #expect(throws: IssueTrackerError.signInRefused) { try await tracker.checkSignIn() }
}

// MARK: - Listing

@Test func `listing asks for the user's visible cards and keeps the open ones of the right shape`() async throws {
    let standIn = TrelloStandInTransport()

    let issues = try await standIn.tracker().myIssues()

    #expect(standIn.paths == ["/1/members/me/cards"])
    #expect(standIn.requests.first?.query == ["filter": "visible", "fields": cardFields])
    // The stand-in also holds archived #40 and a card without a number, both dropped.
    #expect(issues.map(\.key) == ["#44", "#45", "#7"])
    #expect(issues.map(\.title) == [
        "Checkout redirect loops", "Order history shows the wrong currency", "Import the old articles",
    ])
    #expect(issues.map { $0.webAddress?.absoluteString } == [
        "https://trello.com/c/AcmeWb44", "https://trello.com/c/AcmeWb45", "https://trello.com/c/GlxCms07",
    ])
    #expect(issues.allSatisfy { $0.trackerKind == .trello })
}

@Test func `with a board, listing keeps only that board's cards`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker(board: acmeWebBoard).myIssues().map(\.key) == ["#44", "#45"])
    #expect(try await standIn.tracker(board: globexCMSBoard).myIssues().map(\.key) == ["#7"])
}

@Test func `a card whose short link is not eight letters and digits is dropped`() async throws {
    let standIn = TrelloStandInTransport(body: """
    [{"idShort": 1, "name": "Kept", "shortLink": "AcmeWb01", "idBoard": "\(acmeWebBoard)"},
     {"idShort": 2, "name": "Too short", "shortLink": "Acme02", "idBoard": "\(acmeWebBoard)"},
     {"idShort": 3, "name": "Not plain", "shortLink": "Acme/b03", "idBoard": "\(acmeWebBoard)"},
     {"idShort": "4", "name": "Number as text", "shortLink": "AcmeWb04", "idBoard": "\(acmeWebBoard)"},
     "not a card"]
    """)

    #expect(try await standIn.tracker().myIssues().map(\.key) == ["#1"])
}

// MARK: - Search

@Test func `search asks for cards on the user's boards, as a partial match, and keeps what it finds`() async throws {
    let standIn = TrelloStandInTransport()

    let issues = try await standIn.tracker().search("  checkout\n")

    #expect(standIn.paths == ["/1/search"])
    #expect(standIn.requests.first?.query == [
        "query": "checkout", "modelTypes": "cards", "idBoards": "mine", "card_fields": cardFields,
        "cards_limit": "50", "partial": "true",
    ])
    #expect(issues.map(\.key) == ["#44", "#7"])
    #expect(issues.first?.webAddress?.absoluteString == "https://trello.com/c/AcmeWb44")
}

@Test func `with a board, search asks only on that board and keeps only its cards`() async throws {
    let standIn = TrelloStandInTransport()

    let issues = try await standIn.tracker(board: acmeWebBoard).search("checkout")

    #expect(standIn.requests.first?.query["idBoards"] == acmeWebBoard)
    #expect(issues.map(\.key) == ["#44"])
}

@Test(arguments: ["", "   ", "\n\t"])
func `a blank search finds nothing and sends nothing`(text: String) async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker().search(text).isEmpty)
    #expect(standIn.requests.isEmpty)
}

@Test func `a plus sign in a search reaches Trello as a plus sign, not a space`() async throws {
    let standIn = TrelloStandInTransport()

    _ = try await standIn.tracker().search("C++ & more")

    let query = try #require(standIn.requests.first?.url?.query(percentEncoded: true))
    #expect(query.contains("query=C%2B%2B%20%26%20more"))
    #expect(standIn.requests.first?.query["query"] == "C++ & more")
}

@Test func `a search answer without cards finds nothing`() async throws {
    #expect(try await TrelloStandInTransport(body: "{}").tracker().search("checkout").isEmpty)
}

// MARK: - Boards and the member

@Test func `scopes are the user's open boards, sorted by name`() async throws {
    let standIn = TrelloStandInTransport()

    let scopes = try await standIn.tracker().scopes()

    #expect(standIn.paths == ["/1/members/me/boards"])
    #expect(standIn.requests.first?.query == ["filter": "open", "fields": "name"])
    #expect(scopes == [
        TrackerScope(id: acmeWebBoard, name: "Acme web"), TrackerScope(id: globexCMSBoard, name: "Globex CMS"),
    ])
}

@Test func `a board whose id is not plain letters and digits, or of the wrong shape, is not a scope`() async throws {
    let standIn = TrelloStandInTransport(body: """
    [{"id": "\(acmeWebBoard)", "name": "Acme web"}, {"id": "../members/me", "name": "Odd"},
     {"id": "", "name": "Empty"}, {"name": "No id"}, {"id": "60a000000000000000000009"}]
    """)

    #expect(try await standIn.tracker().scopes().map(\.name) == ["Acme web"])
}

@Test func `the member's name is the user's full name`() async throws {
    let standIn = TrelloStandInTransport()

    #expect(try await standIn.tracker().memberName() == "Sample User")
    #expect(standIn.paths == ["/1/members/me"])
    #expect(standIn.requests.first?.query == ["fields": "fullName,username"])
}

@Test(arguments: [
    (#"{"fullName": "  ", "username": "sampleuser"}"#, "sampleuser"),
    (#"{"username": "sampleuser"}"#, "sampleuser"),
    (#"{"fullName": " Sample User\n", "username": "sampleuser"}"#, "Sample User"),
])
func `a blank full name gives way to the user name`(body: String, name: String) async throws {
    #expect(try await TrelloStandInTransport(body: body).tracker().memberName() == name)
}

@Test(arguments: [#"{"fullName": " ", "username": ""}"#, "{}"])
func `a user with neither name is an unexpected answer`(body: String) async throws {
    let tracker = try TrelloStandInTransport(body: body).tracker()

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.memberName() }
}

// MARK: - The key and the token

@Test func `the key and the token travel only in the Authorization header`() async throws {
    let standIn = TrelloStandInTransport()
    let tracker = try standIn.tracker(board: acmeWebBoard)

    _ = try await tracker.memberName()
    _ = try await tracker.scopes()
    _ = try await tracker.myIssues()
    _ = try await tracker.search("checkout")
    _ = try await tracker.issue(for: "#44")
    _ = try await tracker.issue(for: "AcmeWb44")

    #expect(standIn.requests.count == 6)
    for request in standIn.requests {
        let address = try #require(request.url?.absoluteString)
        #expect(request.value(forHTTPHeaderField: "Authorization") == """
        OAuth oauth_consumer_key="acmesamplekey", oauth_token="acmesampletoken"
        """)
        #expect(!address.contains("acmesamplekey") && !address.contains("acmesampletoken"))
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.timeoutInterval == 15)
        #expect(address.hasPrefix("https://api.trello.com/1/"))
    }
}
