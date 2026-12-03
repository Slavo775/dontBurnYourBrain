@testable import DontBurnCore
import Foundation
import Testing

// MARK: - The site address

@Test(arguments: [
    ("https://acme.example", "https://acme.example"),
    ("acme.example", "https://acme.example"),
    ("  https://acme.example/\n", "https://acme.example"),
    ("HTTPS://Acme.Example", "https://acme.example"),
    ("https://acme.example/jira/browse/ACM-412?focused=1#comments", "https://acme.example"),
    ("https://acme.example:443", "https://acme.example"),
    ("https://acme.example:8443/", "https://acme.example:8443"),
    ("http://127.0.0.1:48104", "http://127.0.0.1:48104"),
    ("http://127.0.0.1:80/", "http://127.0.0.1"),
    ("http://localhost:8080", "http://localhost:8080"),
    ("HTTP://LOCALHOST", "http://localhost"),
    ("http://[::1]:8080", "http://[::1]:8080"),
    ("https://127.0.0.1", "https://127.0.0.1"),
])
func `a site address becomes the lowercased root without the default port`(typed: String, root: String) {
    #expect(JiraSite.address(from: typed)?.absoluteString == root)
}

@Test(arguments: [
    "", "   ", "https://", "http://acme.example", "http://127.0.0.2", "http://localhost.acme.example",
    "ftp://acme.example", "file:///code/acme-web", "javascript:alert(1)", "https://acme example",
    "https://acme.example/\u{07}", "https://acme.example/\u{7F}", "https://dev:token@127.0.0.1",
    "https://dev@localhost", "https://acme.example/\(String(repeating: "a", count: 2048))",
])
func `a site address is refused unless https, or http on this Mac, with no sign-in in it`(typed: String) {
    #expect(JiraSite.address(from: typed) == nil)
}

// MARK: - Issue keys

@Test(arguments: [("ACM-412", "ACM-412"), ("acm-412", "ACM-412"), ("A1_B-9", "A1_B-9"), ("GLX-88", "GLX-88")])
func `an issue key is a project key, a dash and a number, read in any case`(text: String, key: String) {
    #expect(JiraTracker.issueKey(text) == key)
}

@Test(arguments: [
    "ACM-0", "ACM-012", "1CM-4", "_CM-4", "ACM412", "ACM-", "-412", "ACM-412 ", "ACM-4x", "ACM--4", "",
    "\(String(repeating: "A", count: 60))-1234",
])
func `anything else is not an issue key`(text: String) {
    #expect(JiraTracker.issueKey(text) == nil)
}

@Test(arguments: [
    (" ACM-412\n", "ACM-412"),
    ("https://acme.example/browse/ACM-412", "ACM-412"),
    ("https://ACME.example/browse/acm-412", "ACM-412"),
    ("https://acme.example/browse/ACM-412?focusedCommentId=1", "ACM-412"),
    ("https://acme.example/jira/software/projects/ACM/boards/1?selectedIssue=ACM-415", "ACM-415"),
    ("https://acme.example/jira/your-work?selectedIssue=acm-398", "ACM-398"),
])
func `a key is read from itself or from an address on the account's own site`(reference: String, key: String) throws {
    #expect(try acmeJira(FakeJira()).issueKey(in: reference) == key)
}

@Test(arguments: [
    "https://globex.example/browse/GLX-88", "https://acme.example:8443/browse/ACM-412",
    "http://acme.example/browse/ACM-412", "acme.example/browse/ACM-412", "https://acme.example/browse",
    "https://acme.example/browse/ACM-412/comments", "https://acme.example/projects/ACM-412",
    "https://acme.example/jira?selectedIssue=Checkout", "Checkout button", "",
    "https://acme.example/browse/ACM-412?x=\(String(repeating: "a", count: 2048))",
])
func `no key is read from another site, another path or plain words`(reference: String) throws {
    #expect(try acmeJira(FakeJira()).issueKey(in: reference) == nil)
}

@Test(arguments: [("ACM", true), ("ACMAPP", true), ("A1_2", true), ("acm", false), ("1ACM", false), ("", false),
                  ("AC-M", false), ("ACM ", false), (String(repeating: "A", count: 65), false)])
func `a project key is capitals, digits and underscores after a capital`(text: String, isKey: Bool) {
    #expect(JiraTracker.isProjectKey(text) == isKey)
}

// MARK: - Search words and JQL strings

@Test(arguments: [
    ("Checkout, button!", "Checkout button"),
    ("  mobile\napp\t", "mobile app"),
    ("ACM-412 checkout", "ACM 412 checkout"),
    (#""x" OR project = X \"#, "x OR project X"),
    ("Acmé café, façade!", "Acmé café façade"),
    ("!!! ...", ""),
    ("", ""),
])
func `search text keeps only words of letters and digits`(text: String, words: String) {
    #expect(JiraTracker.searchWords(text) == words)
}

@Test func `search text keeps at most 20 words and 200 characters`() {
    let many = (1 ... 25).map { "word\($0)" }.joined(separator: " ")
    let long = String(repeating: "a", count: 300)

    #expect(JiraTracker.searchWords(many) == (1 ... 20).map { "word\($0)" }.joined(separator: " "))
    #expect(JiraTracker.searchWords(long) == String(repeating: "a", count: 200))
}

@Test(arguments: [
    ("ACM", #""ACM""#),
    (#"a"b"#, #""a\"b""#),
    (#"a\b"#, #""a\\b""#),
    (#"\""#, #""\\\"""#),
    ("a\u{0}b\nc\u{7F}d\u{1F}", #""abcd""#),
    ("", #""""#),
])
func `a JQL string is quoted, with quotes and backslashes escaped and control characters dropped`(
    text: String, quoted: String,
) {
    #expect(JiraTracker.jqlString(text) == quoted)
}

// MARK: - Waiting after 429

@Test(arguments: [
    ((0, nil), 2), ((1, nil), 4), ((2, nil), 8), ((0, "1"), 2), ((0, "5"), 5), ((0, " 7 "), 7), ((2, "9"), 9),
    ((2, "3"), 8), ((0, "10"), 10), ((0, "abc"), 2), ((0, "-5"), 2), ((0, "1234567"), 2),
] as [((Int, String?), Int)])
func `a retry waits 2, 4, then 8 seconds, or the longer Retry-After`(
    asked: (tries: Int, retryAfter: String?), seconds: Int,
) {
    #expect(JiraTracker.retryDelay(afterTry: asked.tries, retryAfter: asked.retryAfter) == .seconds(seconds))
}

@Test(arguments: [(3, nil), (4, nil), (-1, nil), (0, "11"), (0, "3600"), (1, "120")] as [(Int, String?)])
func `no retry after three tries or when the wait would pass 10 seconds`(tries: Int, retryAfter: String?) {
    #expect(JiraTracker.retryDelay(afterTry: tries, retryAfter: retryAfter) == nil)
}

@Test func `the limits are a 1 MiB answer, 50 issues, 3 retries and 10 seconds of waiting`() {
    #expect(JiraTracker.responseLimit == 1_048_576)
    #expect(JiraTracker.pageSize == 50)
    #expect(JiraTracker.maximumRetries == 3)
    #expect(JiraTracker.maximumWait == 10)
}

// MARK: - The sign-in

@Test func `a sign-in never shows its email or token in a description`() {
    let shown = ["\(acmeSignIn)", String(reflecting: acmeSignIn), String(describing: acmeSignIn)]

    #expect(shown.allSatisfy { !$0.contains(acmeSignIn.token) && !$0.contains(acmeSignIn.email) })
    #expect(shown.allSatisfy { $0 == "JiraSignIn(redacted)" })
}

@Test func `a sign-in survives being kept as JSON`() throws {
    let kept = try JSONEncoder().encode(acmeSignIn)

    #expect(try JSONDecoder().decode(JiraSignIn.self, from: kept) == acmeSignIn)
}
