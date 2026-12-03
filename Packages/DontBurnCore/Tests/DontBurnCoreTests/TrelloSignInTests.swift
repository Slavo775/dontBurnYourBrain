@testable import DontBurnCore
import Foundation
import Testing

// MARK: - What was typed

@Test func `a typed Trello sign-in keeps the key and the token without the whitespace around them`() throws {
    let signIn = try TrackerAccountRoster.trelloSignIn(key: "  acmesamplekey\n", token: "\tacmesampletoken ")

    #expect(signIn == sampleTrelloSignIn)
}

@Test(arguments: [
    ("", "acmesampletoken", TrackerAccountError.invalidKey), ("acmesamplekey", "", .invalidToken),
    ("   ", "acmesampletoken", .invalidKey), ("acme sample key", "acmesampletoken", .invalidKey),
    ("acmesamplekey", "acme\"token", .invalidToken), ("acme:key", "acmesampletoken", .invalidKey),
    ("acmesamplekey", "acme,token", .invalidToken), ("acmesamplekey", "acmetöken", .invalidToken),
    ("acme-sample-key", "acmesampletoken", .invalidKey), ("acmesamplekey", "acme\ntoken", .invalidToken),
    ("acme key", "acme token", .invalidKey),
])
func `a Trello key and token hold only ASCII letters and digits, so neither can break the header`(
    key: String, token: String, error: TrackerAccountError,
) {
    #expect(throws: error) { try TrackerAccountRoster.trelloSignIn(key: key, token: token) }
}

@Test func `a key or a token may be 256 characters long, and no longer`() throws {
    let longest = String(repeating: "a", count: 256)

    #expect(try TrackerAccountRoster.trelloSignIn(key: longest, token: longest) == TrelloSignIn(
        key: longest, token: longest,
    ))
    #expect(throws: TrackerAccountError.invalidKey) {
        try TrackerAccountRoster.trelloSignIn(key: longest + "a", token: "acmesampletoken")
    }
    #expect(throws: TrackerAccountError.invalidToken) {
        try TrackerAccountRoster.trelloSignIn(key: "acmesamplekey", token: longest + "a")
    }
}

@Test func `a Trello sign-in's descriptions show neither the key nor the token`() {
    for text in [
        String(describing: sampleTrelloSignIn), String(reflecting: sampleTrelloSignIn), "\(sampleTrelloSignIn)",
    ] {
        #expect(text == "TrelloSignIn(redacted)")
    }
}

// MARK: - The page that gives a token

@Test func `the authorization page asks Trello for a read-only token that never expires`() throws {
    let page = try #require(TrelloTracker.authorizationPage(key: " acmesamplekey ", appName: "Don't Burn Your Brain"))
    let components = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false))
    let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

    #expect(components.scheme == "https")
    #expect(components.host == "trello.com")
    #expect(components.path == "/1/authorize")
    #expect(query == [
        "scope": "read", "expiration": "never", "response_type": "token", "name": "Don't Burn Your Brain",
        "key": "acmesamplekey",
    ])
    #expect(query["return_url"] == nil)
}

@Test(arguments: ["", "  ", "acme sample key", "acme&scope=write", String(repeating: "a", count: 257)])
func `there is no authorization page for a key that is not well formed`(key: String) {
    #expect(TrelloTracker.authorizationPage(key: key, appName: "Don't Burn Your Brain") == nil)
}

// MARK: - The Dev build's stand-in address

@Test(arguments: [
    ("http://127.0.0.1:8123", "http://127.0.0.1:8123"), ("http://localhost:8123", "http://localhost:8123"),
    ("http://127.0.0.1:8123/", "http://127.0.0.1:8123"), ("http://localhost", "http://localhost"),
])
func `the stand-in is plain http on this Mac, with an optional port`(raw: String, address: String) {
    #expect(TrelloStandIn.address(from: raw) == address)
}

@Test(arguments: [
    "https://127.0.0.1:8123", "http://192.168.1.10:8123", "http://acme.example", "http://127.0.0.2:8123",
    "http://sample@127.0.0.1:8123", "http://sample:secret@127.0.0.1:8123", "http://127.0.0.1:8123/1",
    "http://127.0.0.1:8123?key=a", "http://127.0.0.1:8123#a", "127.0.0.1:8123", "file:///tmp/trello", "",
    "http://localhost.acme.example", "ftp://127.0.0.1",
])
func `any other stand-in address is refused`(raw: String) {
    #expect(TrelloStandIn.address(from: raw) == nil)
}

@Test func `a stand-in address of up to 64 characters is read, and a longer one is not`() {
    // Zeros in front of the port keep the address the same while making it longer.
    let longest = "http://127.0.0.1:" + String(repeating: "0", count: 64 - 21) + "8123"

    #expect(longest.utf8.count == 64)
    #expect(TrelloStandIn.address(from: longest) == "http://127.0.0.1:8123")
    #expect(TrelloStandIn.address(from: "http://127.0.0.1:0" + longest.dropFirst(17)) == nil)
}
