@testable import DontBurnCore
import Foundation
import Testing

// MARK: - Requests

@Test func `asks for the signed-in user with Basic auth, JSON, a timeout and the size cap`() async throws {
    let fake = FakeJira([Acme.myselfPath: [.ok(Acme.myself)]])

    try await acmeJira(fake).checkSignIn()

    let request = try #require(fake.requests.first)
    let expected = Data("\(acmeSignIn.email):\(acmeSignIn.token)".utf8).base64EncodedString()
    #expect(request.url?.absoluteString == "https://acme.example/rest/api/3/myself")
    #expect(request.httpMethod == "GET")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic \(expected)")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    #expect(request.timeoutInterval == 15)
    #expect(fake.limits == [1_048_576])
}

@Test func `my open issues are asked with JQL for the user's open issues, their summary only`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([Acme.checkout]))]])

    _ = try await acmeJira(fake).myIssues()

    #expect(fake.paths == [Acme.searchPath])
    #expect(fake.query("jql") == ["assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC"])
    #expect(fake.query("fields") == ["summary"])
    #expect(fake.query("maxResults") == ["50"])
}

@Test func `a project's scope narrows the JQL to that project, quoted`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([]))]])
    let tracker = try acmeJira(fake, scope: "ACM")

    _ = try await tracker.myIssues()
    _ = try await tracker.search("checkout button")

    #expect(fake.query("jql") == [
        #"assignee = currentUser() AND statusCategory != Done AND project = "ACM" ORDER BY updated DESC"#,
        #"text ~ "checkout button" AND project = "ACM" ORDER BY updated DESC"#,
    ])
}

@Test func `a scope that is not a plain key is escaped in the JQL and a plus is sent encoded`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([]))]])

    _ = try await acmeJira(fake, scope: #"A+B" OR x = "y"#).myIssues()

    let query = try #require(fake.requests.first?.url?.query(percentEncoded: true))
    #expect(fake.query("jql").first == """
    assignee = currentUser() AND statusCategory != Done AND project = "A+B\\" OR x = \\"y" ORDER BY updated DESC
    """)
    #expect(query.contains("A%2BB"))
    #expect(!query.contains("+"))
}

@Test func `a search by words asks for the words only, as one quoted JQL text`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([Acme.checkout]))]])

    let found = try await acmeJira(fake).search(#"Checkout, "button"!"#)

    #expect(found.map(\.key) == ["ACM-412"])
    #expect(fake.query("jql") == [#"text ~ "Checkout button" ORDER BY updated DESC"#])
}

@Test(arguments: ["", "   ", "!!! ...", "\n\t"])
func `a search with no words asks nothing and finds nothing`(text: String) async throws {
    let fake = FakeJira()

    #expect(try await acmeJira(fake).search(text).isEmpty)
    #expect(fake.requests.isEmpty)
}

@Test(arguments: ["ACM-412", "acm-412", " ACM-412 ", "https://acme.example/browse/ACM-412"])
func `a search for a key or its address looks that issue up`(text: String) async throws {
    let fake = FakeJira([Acme.issuePath("ACM-412"): [.ok(Acme.checkout)]])

    let found = try await acmeJira(fake).search(text)

    #expect(found.map(\.key) == ["ACM-412"])
    #expect(fake.paths == [Acme.issuePath("ACM-412")])
    #expect(fake.query("fields") == ["summary"])
}

@Test func `a search for a key that does not exist finds nothing`() async throws {
    let fake = FakeJira([Acme.issuePath("ACM-999"): [Acme.notFound]])

    #expect(try await acmeJira(fake).search("ACM-999").isEmpty)
}

// MARK: - Look-up

@Test(arguments: [
    "ACM-412", "https://acme.example/browse/ACM-412",
    "https://acme.example/jira/software/projects/ACM/boards/1?selectedIssue=ACM-412",
])
func `a look-up by key, by browse address or by selectedIssue finds the issue`(reference: String) async throws {
    let fake = FakeJira([Acme.issuePath("ACM-412"): [.ok(Acme.checkout)]])

    let issue = try await acmeJira(fake).issue(for: reference)

    #expect(issue == DontBurnCore.Issue(
        trackerKind: .jira, key: "ACM-412", title: "Checkout button stays disabled",
        webAddress: URL(string: "https://acme.example/browse/ACM-412"),
    ))
}

@Test(arguments: [
    "https://globex.example/browse/GLX-88", "Checkout button", "https://acme.example:8443/browse/ACM-412",
])
func `a look-up of another site's address or of words asks nothing and finds nothing`(reference: String) async throws {
    let fake = FakeJira()

    #expect(try await acmeJira(fake).issue(for: reference) == nil)
    #expect(fake.requests.isEmpty)
}

@Test func `a look-up of a key Jira does not know finds nothing`() async throws {
    let fake = FakeJira([Acme.issuePath("ACM-999"): [Acme.notFound]])

    #expect(try await acmeJira(fake).issue(for: "ACM-999") == nil)
}

// MARK: - Parsing

@Test func `my open issues keep Jira's order, each with its key, summary and browse address`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(Acme.search([Acme.rounding, Acme.checkout]))]])

    let issues = try await acmeJira(fake).myIssues()

    #expect(issues.map(\.key) == ["ACM-415", "ACM-412"])
    #expect(issues.map(\.title) == ["Currency rounding on invoices", "Checkout button stays disabled"])
    #expect(issues.map { $0.webAddress?.absoluteString } == [
        "https://acme.example/browse/ACM-415", "https://acme.example/browse/ACM-412",
    ])
    #expect(issues.allSatisfy { $0.trackerKind == .jira })
}

@Test func `an empty page is no issues`() async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(#"{"issues":[]}"#)]])

    #expect(try await acmeJira(fake).myIssues().isEmpty)
}

@Test func `the scopes are read across pages until the last`() async throws {
    let fake = FakeJira([Acme.projectsPath: [
        .ok(Acme.projects([("ACM", "Acme Web Shop"), ("ACMAPP", "Acme Mobile App")], isLast: false)),
        .ok(Acme.projects([("ACMOPS", "Acme Operations")], isLast: true)),
    ]])

    let scopes = try await acmeJira(fake).scopes()

    #expect(scopes == [
        TrackerScope(id: "ACM", name: "Acme Web Shop"), TrackerScope(id: "ACMAPP", name: "Acme Mobile App"),
        TrackerScope(id: "ACMOPS", name: "Acme Operations"),
    ])
    #expect(fake.query("startAt") == ["0", "2"])
    #expect(fake.query("maxResults") == ["100", "100"])
    #expect(fake.query("orderBy") == ["key", "key"])
}

@Test(arguments: [nil, true] as [Bool?])
func `a page without isLast, or the last one, ends the scopes`(isLast: Bool?) async throws {
    let fake = FakeJira([Acme.projectsPath: [.ok(Acme.projects([("ACM", "Acme Web Shop")], isLast: isLast))]])

    #expect(try await acmeJira(fake).scopes().map(\.id) == ["ACM"])
    #expect(fake.requests.count == 1)
}

@Test func `an empty page ends the scopes even when Jira says more follow`() async throws {
    let fake = FakeJira([Acme.projectsPath: [.ok(Acme.projects([], isLast: false))]])

    #expect(try await acmeJira(fake).scopes().isEmpty)
    #expect(fake.requests.count == 1)
}

@Test func `the scopes stop after ten pages of a site that never says last`() async throws {
    let fake = FakeJira([Acme.projectsPath: [.ok(Acme.projects([("ACM", "Acme Web Shop")], isLast: false))]])

    #expect(try await acmeJira(fake).scopes().count == 10)
    #expect(fake.requests.count == 10)
}

// MARK: - Refused answers

private let longSummary = String(repeating: "a", count: 1025)

@Test(arguments: [
    #"{"isLast":true}"#,
    #"{"issues":[{"key":"ACM-412"}]}"#,
    #"{"issues":[{"key":"ACM-412","fields":{}}]}"#,
    #"{"issues":[{"key":412,"fields":{"summary":"Checkout"}}]}"#,
    #"{"issues":{"key":"ACM-412"}}"#,
    "<html><body>Acme intranet</body></html>",
    "",
    Acme.search([Acme.issue("acm-412", "Checkout")]),
    Acme.search([Acme.issue("ACM 412", "Checkout")]),
    Acme.search([Acme.issue("ACM-412/../../myself", "Checkout")]),
    Acme.search([Acme.issue("ACM-412", longSummary)]),
    Acme.search(Array(repeating: Acme.checkout, count: 51)),
])
func `a search answer of the wrong shape, with a bad key, a long summary or too many issues is refused`(
    body: String,
) async throws {
    let fake = FakeJira([Acme.searchPath: [.ok(body)]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).myIssues() }
}

@Test func `a summary of 1024 bytes and a page of 50 issues are still read`() async throws {
    let summary = String(repeating: "é", count: 512)
    let fake = FakeJira([Acme.searchPath: [
        .ok(Acme.search([Acme.issue("ACM-412", summary)])),
        .ok(Acme.search(Array(repeating: Acme.checkout, count: 50))),
    ]])
    let tracker = try acmeJira(fake)

    #expect(try await tracker.myIssues().map(\.title) == [summary])
    #expect(try await tracker.myIssues().count == 50)
}

@Test(arguments: [
    Acme.projects([("acm", "Acme Web Shop")], isLast: true),
    Acme.projects([("ACM-1", "Acme Web Shop")], isLast: true),
    Acme.projects([("ACM", longSummary)], isLast: true),
    Acme.projects(Array(repeating: ("ACM", "Acme Web Shop"), count: 101), isLast: true),
    #"{"isLast":true,"values":[{"key":"ACM"}]}"#,
    #"{"isLast":true}"#,
])
func `a projects answer with a bad key, a long name, too many projects or the wrong shape is refused`(
    body: String,
) async throws {
    let fake = FakeJira([Acme.projectsPath: [.ok(body)]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).scopes() }
}

@Test(arguments: [
    Acme.issue("acm-412", "Checkout"),
    #"{"key":"ACM-412"}"#,
    "[]",
])
func `a look-up answer with a bad key or the wrong shape is refused`(body: String) async throws {
    let fake = FakeJira([Acme.issuePath("ACM-412"): [.ok(body)]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).issue(for: "ACM-412") }
}

@Test(arguments: [#"{"accountId":""}"#, #"{"displayName":"Acme Developer"}"#, "{}", "null"])
func `refuses an answer without the user's account id`(body: String) async throws {
    let fake = FakeJira([Acme.myselfPath: [.ok(body)]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).checkSignIn() }
}

@Test func `an answer over 1 MiB is refused, and one of exactly 1 MiB is read`() async throws {
    let padded = Acme.myself + String(repeating: " ", count: JiraTracker.responseLimit - Acme.myself.utf8.count)
    let fits = FakeJira([Acme.myselfPath: [.ok(padded)]])
    let over = FakeJira([Acme.myselfPath: [.ok(padded + " ")]])

    try await acmeJira(fits).checkSignIn()
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(over).checkSignIn() }
}

// MARK: - Statuses and the transport

@Test(arguments: [
    (401, IssueTrackerError.signInRefused), (403, .noPermission), (404, .notFound), (400, .unexpectedResponse),
    (500, .unexpectedResponse), (503, .unexpectedResponse), (302, .unexpectedResponse), (301, .unexpectedResponse),
    (204, .unexpectedResponse), (418, .unexpectedResponse),
] as [(Int, IssueTrackerError)])
func `each status Jira answers maps to what the user can do`(status: Int, error: IssueTrackerError) async throws {
    let fake = FakeJira([Acme.myselfPath: [JiraAnswer(status, #"{"errorMessages":["Acme"],"errors":{}}"#)]])

    await #expect(throws: error) { try await acmeJira(fake).checkSignIn() }
}

private let hiddenScope = JiraAnswer(
    400, #"{"errorMessages":["The value 'ACMOLD' does not exist for the field 'project'."],"errors":{}}"#,
)

@Test func `a 400 on a scoped search means the scope cannot be seen`() async throws {
    let tracker = try acmeJira(FakeJira([Acme.searchPath: [hiddenScope]]), scope: "ACMOLD")

    await #expect(throws: IssueTrackerError.scopeNotVisible) { try await tracker.myIssues() }
    await #expect(throws: IssueTrackerError.scopeNotVisible) { try await tracker.search("checkout") }
}

@Test func `a 400 elsewhere, or on a search with no scope, is an answer the app can't read`() async throws {
    let fake = FakeJira([Acme.searchPath: [hiddenScope], Acme.projectsPath: [hiddenScope]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).myIssues() }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake, scope: "ACM").scopes() }
}

@Test(arguments: [URLError.Code.notConnectedToInternet, .timedOut, .cannotConnectToHost, .cannotFindHost,
                  .networkConnectionLost, .secureConnectionFailed])
func `a network failure means the site could not be reached`(code: URLError.Code) async throws {
    let fake = FakeJira(failure: URLError(code))

    await #expect(throws: IssueTrackerError.unreachable) { try await acmeJira(fake).checkSignIn() }
}

@Test func `a cancelled request is a cancellation, not an error to show`() async throws {
    let fake = FakeJira(failure: URLError(.cancelled))

    await #expect(throws: CancellationError.self) { try await acmeJira(fake).myIssues() }
}

@Test func `the transport's own refusal of an oversize answer passes through`() async throws {
    let fake = FakeJira(failure: IssueTrackerError.unexpectedResponse)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await acmeJira(fake).scopes() }
}

// MARK: - 429

@Test func `a 429 is tried again after 2 and 4 seconds, without really waiting`() async throws {
    let fake = FakeJira([Acme.myselfPath: [.tooMany, .tooMany, .ok(Acme.myself)]])
    let clock = SkippingClock()

    try await acmeJira(fake, clock: clock).checkSignIn()

    #expect(clock.sleeps == [.seconds(2), .seconds(4)])
    #expect(fake.requests.count == 3)
}

@Test func `a site that keeps answering 429 is busy after three retries`() async throws {
    let fake = FakeJira([Acme.myselfPath: [.tooMany]])
    let clock = SkippingClock()

    await #expect(throws: IssueTrackerError.busy) { try await acmeJira(fake, clock: clock).checkSignIn() }
    #expect(clock.sleeps == [.seconds(2), .seconds(4), .seconds(8)])
    #expect(fake.requests.count == 4)
}

@Test func `a longer Retry-After is honoured, and one over 10 seconds gives up at once`() async throws {
    let fiveSeconds = JiraAnswer(429, "", headers: ["Retry-After": "5"])
    let anHour = JiraAnswer(429, "", headers: ["Retry-After": "3600"])
    let honoured = SkippingClock()
    let refused = SkippingClock()
    let patient = FakeJira([Acme.searchPath: [fiveSeconds, .ok(Acme.search([]))]])
    let impatient = FakeJira([Acme.searchPath: [anHour]])

    _ = try await acmeJira(patient, clock: honoured).myIssues()
    await #expect(throws: IssueTrackerError.busy) { try await acmeJira(impatient, clock: refused).myIssues() }

    #expect(honoured.sleeps == [.seconds(5)])
    #expect(refused.sleeps.isEmpty)
    #expect(impatient.requests.count == 1)
}

// MARK: - Capabilities

@Test func `a Jira tracker lists, searches, looks up, links time and lists scopes, but keeps no time yet`() throws {
    let tracker: any IssueTracking = try acmeJira(FakeJira())

    #expect(tracker.capabilities == [.listMyIssues, .search, .lookUp, .linkTime, .listScopes])
    #expect(!tracker.capabilities.contains(.keepTime))
}
