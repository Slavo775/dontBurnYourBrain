@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #255: a Jira account's sign-in goes only to the site kept with it in
// its Keychain item, whatever address the store holds. The sign-ins are made up.

/// A Jira account whose store says `address` and whose Keychain item holds
/// `site`, or no site with `nil`, as an item kept before sites were.
private struct JiraDesk {
    let secrets = RecordingSecrets()
    let fake = FakeJira([Acme.myselfPath: [.ok(Acme.myself)]])
    let account: TrackerAccount
    let roster: TrackerAccountRoster

    init(address: String, site: String?) throws {
        account = TrackerAccount(kind: .jira, baseAddress: address, displayName: "Acme Jira")
        roster = try TrackerAccountRoster(context: ModelContext(ModelStore.inMemory()), secrets: secrets)
        let fields = ["email": acmeSignIn.email, "token": acmeSignIn.token, "site": site].compactMapValues(\.self)
        let item = try #require(try String(bytes: JSONEncoder().encode(fields), encoding: .utf8))
        secrets.put(item, for: account.keychainItemID)
    }

    /// Makes the account's tracker and asks its site for the sign-in, as Test in Settings does.
    func test() async throws {
        try await roster.tracker(for: account, scope: nil, transport: fake, clock: SkippingClock()).checkSignIn()
    }

    /// The scheme, host and port each request went to.
    var addresses: [String] {
        fake.requests.map { request in
            let port = request.url?.port.map { ":\($0)" } ?? ""
            return "\(request.url?.scheme ?? "")://\(request.url?.host() ?? "")\(port)"
        }
    }

    /// The site the item holds now.
    var keptSite: String? {
        get throws { try roster.jiraSignIn(for: account).site }
    }
}

@Test(arguments: [
    "https://globex.example", "https://acme.example:8443", "http://127.0.0.1:8123", "http://acme.example", "",
])
func `a Jira account whose address is not its sign-in's site sends nothing`(address: String) async throws {
    let desk = try JiraDesk(address: address, site: "https://acme.example")

    await #expect(throws: TrackerAccountError.siteMismatch) { try await desk.test() }

    #expect(desk.fake.requests.isEmpty)
    #expect(desk.secrets.log.isEmpty)
    #expect(try desk.keptSite == "https://acme.example")

    // Put back, the address works again.
    desk.account.baseAddress = "https://acme.example"
    try await desk.test()
    #expect(desk.addresses == ["https://acme.example"])
    #expect(desk.secrets.log.isEmpty)
}

@Test(arguments: ["HTTPS://ACME.example", "https://acme.example:443", "https://acme.example/", "acme.example"])
func `an address that only spells the sign-in's site another way is the same site`(spelling: String) async throws {
    let stored = try JiraDesk(address: spelling, site: "https://acme.example")
    let kept = try JiraDesk(address: "https://acme.example", site: spelling)

    try await stored.test()
    try await kept.test()

    #expect(stored.addresses + kept.addresses == ["https://acme.example", "https://acme.example"])
    #expect(stored.secrets.log + kept.secrets.log == [])
}

@Test(arguments: ["", "http://acme.example", "not a site"])
func `an item whose site can't be used is refused, and never takes the stored address`(site: String) async throws {
    // The same text in the store makes them no more equal.
    for address in ["https://acme.example", site] {
        let desk = try JiraDesk(address: address, site: site)

        await #expect(throws: TrackerAccountError.siteMismatch) { try await desk.test() }

        #expect(desk.fake.requests.isEmpty)
        #expect(desk.secrets.log.isEmpty)
        #expect(try desk.keptSite == site)
    }
}

// MARK: - An item kept before sites were

@Test func `an old item takes the account's address once, and holds to it from then on`() async throws {
    let desk = try JiraDesk(address: "https://ACME.example:443/", site: nil)

    try await desk.test()

    #expect(try desk.roster.jiraSignIn(for: desk.account) == acmeSignIn)
    #expect(desk.secrets.log == ["save \(desk.account.keychainItemID)"])

    try await desk.test()
    #expect(desk.addresses == ["https://acme.example", "https://acme.example"])
    #expect(desk.secrets.log.count == 1)

    desk.account.baseAddress = "https://globex.example"
    await #expect(throws: TrackerAccountError.siteMismatch) { try await desk.test() }
    #expect(desk.fake.requests.count == 2)
    #expect(desk.secrets.log.count == 1)
}

@Test func `an old item of an account whose address can't be used stays as it was`() async throws {
    let desk = try JiraDesk(address: "http://acme.example", site: nil)

    await #expect(throws: TrackerAccountError.invalidSiteAddress) { try await desk.test() }

    #expect(desk.fake.requests.isEmpty)
    #expect(desk.secrets.log.isEmpty)
    #expect(try desk.keptSite == nil)
}

@Test func `an old item the Keychain won't rewrite sends nothing, and the next try writes it again`() async throws {
    let desk = try JiraDesk(address: "https://acme.example", site: nil)
    desk.secrets.refuseSaves(true)

    await #expect(throws: RecordingSecrets.Refusal.self) { try await desk.test() }

    #expect(desk.fake.requests.isEmpty)
    #expect(try desk.keptSite == nil)

    desk.secrets.refuseSaves(false)
    try await desk.test()
    #expect(desk.addresses == ["https://acme.example"])
    #expect(try desk.keptSite == "https://acme.example")
    #expect(desk.secrets.log.count == 2)
}
