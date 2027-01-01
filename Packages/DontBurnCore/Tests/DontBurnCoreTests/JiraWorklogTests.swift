@testable import DontBurnCore
import Foundation
import Testing

// Card #111: Jira's time side. Each call's method, path and body, comments as
// Atlassian Document Format, starts with their offset, refused references,
// the status codes of a write, an unanswered write against one that never
// left, and answers of the wrong shape. Nothing reaches the network.

private let worklogs412 = "/rest/api/3/issue/ACM-412/worklog"
private let worklog20003 = "/rest/api/3/issue/ACM-412/worklog/20003"

/// A worklog as Jira answers it, in the shape of Atlassian's REST v3 examples.
private func worklogAnswer(
    id: String = "20003", seconds: Int = 2700, started: String = "2026-01-15T10:00:00.000+0100",
    author: String = "acme-0001", comment: String? = nil,
) -> String {
    let note = comment.map { #","comment":\#($0)"# } ?? ""
    return #"{"self":"https://acme.example\#(worklog20003)","author":{"accountId":"\#(author)"},"id":"\#(id)","#
        + #""issueId":"10412","started":"\#(started)","timeSpentSeconds":\#(seconds)\#(note)}"#
}

/// A one-paragraph comment in Atlassian Document Format.
private func document(_ text: String) -> String {
    #"{"type":"doc","version":1,"content":[{"type":"paragraph","content":[{"type":"text","text":"\#(text)"}]}]}"#
}

/// The JSON body of the `index`th request, as a dictionary.
private func body(_ fake: FakeJira, _ index: Int = 0) throws -> [String: Any] {
    let data = try #require(fake.requests[index].httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

/// The paragraphs of the comment in `body`, each as its text, or `nil` for an empty paragraph.
private func paragraphs(_ body: [String: Any]) throws -> [String?] {
    let comment = try #require(body["comment"] as? [String: Any])
    #expect(comment["type"] as? String == "doc")
    #expect(comment["version"] as? Int == 1)
    let content = try #require(comment["content"] as? [[String: Any]])
    return content.map { paragraph in
        #expect(paragraph["type"] as? String == "paragraph")
        return (paragraph["content"] as? [[String: Any]])?.first?["text"] as? String
    }
}

/// 45 minutes from 10:00 on Prague's clock on nine's day, with `comment`.
private func draft(_ comment: String = "", seconds: Int = 2700, start: Date = nine) -> WorklogDraft {
    WorklogDraft(seconds: seconds, start: start, timeZone: prague.timeZone, comment: comment)
}

// MARK: - Calls

@Test func `an add posts the seconds, the start with its offset and the comment to the worklogs`() async throws {
    let fake = FakeJira([worklogs412: [JiraAnswer(201, worklogAnswer(comment: document("Checkout")))]])

    let made = try await acmeJira(fake).addWorklog(draft("Checkout"), to: "ACM-412")

    #expect(made == Worklog(id: "20003", seconds: 2700, comment: "Checkout"))
    let request = try #require(fake.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://acme.example\(worklogs412)")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Basic ") == true)
    #expect(fake.limits == [JiraTracker.responseLimit])
    let sent = try body(fake)
    #expect(Set(sent.keys) == ["timeSpentSeconds", "started", "comment"])
    #expect(sent["timeSpentSeconds"] as? Int == 2700)
    #expect(sent["started"] as? String == "2026-01-15T10:00:00.000+0100")
    #expect(try paragraphs(sent) == ["Checkout"])
}

@Test func `an add with no comment sends none, and one of several lines sends a paragraph per line`() async throws {
    let fake = FakeJira([worklogs412: [JiraAnswer(201, worklogAnswer())]])
    let jira = try acmeJira(fake)

    _ = try await jira.addWorklog(draft(), to: "acm-412")
    _ = try await jira.addWorklog(draft("Checkout\n\n\"fixed\" ✓"), to: "ACM-412")

    #expect(try body(fake, 0)["comment"] == nil)
    #expect(try paragraphs(body(fake, 1)) == ["Checkout", nil, "\"fixed\" ✓"])
    #expect(fake.paths == [worklogs412, worklogs412])
}

@Test func `an update puts only the seconds and the comment, and an empty comment clears it`() async throws {
    let fake = FakeJira([worklog20003: [.ok(worklogAnswer(seconds: 3600))]])
    let jira = try acmeJira(fake)

    let changed = try await jira.updateWorklog("20003", on: "ACM-412", seconds: 3600, comment: "Checkout")
    _ = try await jira.updateWorklog("20003", on: "ACM-412", seconds: 3600, comment: "")

    #expect(changed == Worklog(id: "20003", seconds: 3600, comment: ""))
    #expect(fake.requests.map(\.httpMethod) == ["PUT", "PUT"])
    #expect(fake.paths == [worklog20003, worklog20003])
    let first = try body(fake, 0)
    #expect(Set(first.keys) == ["timeSpentSeconds", "comment"])
    #expect(try paragraphs(first) == ["Checkout"])
    let cleared = try #require(try body(fake, 1)["comment"] as? [String: Any])
    #expect(cleared["type"] as? String == "doc")
    #expect((cleared["content"] as? [Any])?.isEmpty == true)
}

@Test func `a removal deletes the worklog and reads no answer`() async throws {
    let fake = FakeJira([worklog20003: [JiraAnswer(204, "")]])

    try await acmeJira(fake).removeWorklog("20003", from: "ACM-412")

    #expect(fake.requests.map(\.httpMethod) == ["DELETE"])
    #expect(fake.paths == [worklog20003])
    #expect(fake.requests.first?.httpBody == nil)
}

@Test func `a worklog is read by its id, with its comment as plain text, and one that is gone is nil`() async throws {
    let comment = #"{"type":"doc","version":1,"content":[{"type":"paragraph","content":["#
        + #"{"type":"text","text":"Check"},{"type":"hardBreak"},{"type":"text","text":"out"}]},"#
        + #"{"type":"paragraph"},{"type":"paragraph","content":[{"type":"text","text":"done"}]}]}"#
    let fake = FakeJira([
        worklog20003: [.ok(worklogAnswer(comment: comment))],
        "/rest/api/3/issue/ACM-412/worklog/20004": [JiraAnswer(404, #"{"errorMessages":["No worklog"]}"#)],
    ])
    let jira = try acmeJira(fake)

    let read = Worklog(id: "20003", seconds: 2700, comment: "Check\nout\n\ndone")
    #expect(try await jira.worklog("20003", on: "ACM-412") == read)
    #expect(try await jira.worklog("20004", on: "ACM-412") == nil)
    #expect(fake.requests.map(\.httpMethod) == ["GET", "GET"])
}

/// A start on a time zone's clock, and how Jira reads it.
struct WrittenStart: Sendable {
    let zone: String
    let date: Date
    let written: String
}

@Test(arguments: [
    WrittenStart(zone: "Europe/Prague", date: nine, written: "2026-01-15T10:00:00.000+0100"),
    WrittenStart(zone: "Europe/Prague", date: local(7, 1, 23, 59, second: 59), written: "2026-07-01T23:59:59.000+0200"),
    WrittenStart(zone: "UTC", date: nine, written: "2026-01-15T09:00:00.000+0000"),
    WrittenStart(zone: "Asia/Kolkata", date: nine, written: "2026-01-15T14:30:00.000+0530"),
    WrittenStart(zone: "America/St_Johns", date: nine, written: "2026-01-15T05:30:00.000-0330"),
])
func `a start is written on the Mac's clock with its offset, as Jira reads it`(start: WrittenStart) throws {
    let zone = try #require(TimeZone(identifier: start.zone))

    #expect(JiraTracker.jiraTime(start.date, in: zone) == start.written)
}

// MARK: - Finding a lost add

@Test func `a lost add is looked for by its author, its seconds and a start within a minute`() async throws {
    let page = #"{"startAt":0,"maxResults":100,"total":5,"worklogs":["#
        + worklogAnswer(id: "1", author: "someone-else") + ","
        + worklogAnswer(id: "2", seconds: 2760) + ","
        + worklogAnswer(id: "3", started: "2026-01-15T10:01:00.000+0100") + ","
        + worklogAnswer(id: "4", started: "2026-01-15T09:00:59.000+0000") + ","
        + worklogAnswer(id: "5") + "]}"
    let fake = FakeJira([Acme.myselfPath: [.ok(Acme.myself)], worklogs412: [.ok(page)]])

    let found = try await acmeJira(fake).worklog(matching: draft(), on: "ACM-412")

    #expect(found == Worklog(id: "4", seconds: 2700, comment: ""))
    #expect(fake.paths == [Acme.myselfPath, worklogs412])
    let started = Int(nine.timeIntervalSince1970 * 1000)
    #expect(fake.query("startedAfter").last == String(started - 60000))
    #expect(fake.query("startedBefore").last == String(started + 60000))
    #expect(fake.query("maxResults").last == "100")

    // One that another row holds is passed over for the next that fits.
    let next = try await acmeJira(fake).worklog(matching: draft(), on: "ACM-412", besides: ["4", "1"])
    #expect(next?.id == "5")
    #expect(try await acmeJira(fake).worklog(matching: draft(), on: "ACM-412", besides: ["4", "5"]) == nil)
}

@Test func `no worklog that fits, or an issue that is gone, finds nothing`() async throws {
    let page = #"{"worklogs":["# + worklogAnswer(author: "someone-else") + "]}"
    let fits = FakeJira([Acme.myselfPath: [.ok(Acme.myself)], worklogs412: [.ok(page)]])
    let gone = FakeJira([Acme.myselfPath: [.ok(Acme.myself)], worklogs412: [Acme.notFound]])

    #expect(try await acmeJira(fits).worklog(matching: draft(), on: "ACM-412") == nil)
    #expect(try await acmeJira(gone).worklog(matching: draft(), on: "ACM-412") == nil)
}

// MARK: - References

@Test(arguments: ["ACM-412/../myself", "../myself", "ACM-412?x=1", "ACM-412#", "ACM 412", "", "ACM-0", "-412"])
func `an issue key that is not a plain key never reaches a path`(key: String) async throws {
    let fake = FakeJira()
    let jira = try acmeJira(fake)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.addWorklog(draft(), to: key) }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.worklog("20003", on: key) }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.worklog(matching: draft(), on: key) }
    #expect(fake.requests.isEmpty)
}

@Test(arguments: ["", "../20003", "20003/..", "2000a", "-1", "1.5", "123456789012345678901", " 20003"])
func `a worklog id that is not 1 to 20 digits never reaches a path`(id: String) async throws {
    let fake = FakeJira()
    let jira = try acmeJira(fake)

    await #expect(throws: IssueTrackerError.unexpectedResponse) {
        try await jira.updateWorklog(id, on: "ACM-412", seconds: 60, comment: "")
    }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.removeWorklog(id, from: "ACM-412") }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.worklog(id, on: "ACM-412") }
    #expect(fake.requests.isEmpty)
}

@Test func `a worklog id of exactly 20 digits is taken`() async throws {
    let id = "12345678901234567890"
    let fake = FakeJira(["/rest/api/3/issue/ACM-412/worklog/\(id)": [JiraAnswer(204, "")]])

    try await acmeJira(fake).removeWorklog(id, from: "ACM-412")

    #expect(fake.requests.count == 1)
}

// MARK: - Status codes and failures

@Test(arguments: [
    (400, IssueTrackerError.noPermission), (403, .noPermission), (401, .signInRefused), (404, .notFound),
    (500, .unexpectedResponse), (302, .unexpectedResponse),
] as [(Int, IssueTrackerError)])
func `a write's status says why it failed, and a 400 means no permission`(
    status: Int, error: IssueTrackerError,
) async {
    let fake = FakeJira([worklogs412: [JiraAnswer(status, #"{"errorMessages":["No."]}"#)]])

    await #expect(throws: error) { try await acmeJira(fake).addWorklog(draft(), to: "ACM-412") }
}

@Test func `a 400 on a read is an answer the app can't read, and a 404 on a removal is not found`() async throws {
    let fake = FakeJira([
        worklog20003: [JiraAnswer(400, "{}")],
        "/rest/api/3/issue/ACM-412/worklog/20004": [Acme.notFound],
    ])
    let jira = try acmeJira(fake)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.worklog("20003", on: "ACM-412") }
    await #expect(throws: IssueTrackerError.notFound) { try await jira.removeWorklog("20004", from: "ACM-412") }
}

@Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .badServerResponse, .resourceUnavailable])
func `a write that may have reached Jira and got no answer is unanswered`(code: URLError.Code) async throws {
    let jira = try acmeJira(FakeJira(failure: URLError(code)))

    await #expect(throws: IssueTrackerError.noAnswer) { try await jira.addWorklog(draft(), to: "ACM-412") }
    await #expect(throws: IssueTrackerError.noAnswer) {
        try await jira.updateWorklog("20003", on: "ACM-412", seconds: 60, comment: "")
    }
    await #expect(throws: IssueTrackerError.noAnswer) { try await jira.removeWorklog("20003", from: "ACM-412") }
}

@Test(arguments: [URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                  .secureConnectionFailed, .serverCertificateUntrusted, .appTransportSecurityRequiresSecureConnection])
func `a write that never left is unreachable, so nothing went out`(code: URLError.Code) async throws {
    let jira = try acmeJira(FakeJira(failure: URLError(code)))

    await #expect(throws: IssueTrackerError.unreachable) { try await jira.addWorklog(draft(), to: "ACM-412") }
    await #expect(throws: IssueTrackerError.unreachable) { try await jira.removeWorklog("20003", from: "ACM-412") }
}

@Test func `a read with no answer is unreachable, and a cancelled write is a cancellation`() async throws {
    let lost = try acmeJira(FakeJira(failure: URLError(.timedOut)))
    let cancelled = try acmeJira(FakeJira(failure: URLError(.cancelled)))

    await #expect(throws: IssueTrackerError.unreachable) { try await lost.worklog("20003", on: "ACM-412") }
    await #expect(throws: IssueTrackerError.unreachable) { try await lost.worklog(matching: draft(), on: "ACM-412") }
    await #expect(throws: CancellationError.self) { try await cancelled.addWorklog(draft(), to: "ACM-412") }
}

@Test func `a write answered 429 is tried again as Jira asks, then busy, each try under the size cap`() async {
    let fake = FakeJira([worklogs412: [JiraAnswer(429, "{}", headers: ["Retry-After": "3"])]])
    let clock = SkippingClock()

    await #expect(throws: IssueTrackerError.busy) {
        try await acmeJira(fake, clock: clock).addWorklog(draft(), to: "ACM-412")
    }

    #expect(fake.requests.map(\.httpMethod) == ["POST", "POST", "POST", "POST"])
    #expect(clock.sleeps == [.seconds(3), .seconds(4), .seconds(8)])
    #expect(fake.limits == Array(repeating: JiraTracker.responseLimit, count: 4))
}

@Test func `a write answered 429 once goes through on the next try`() async throws {
    let fake = FakeJira([worklog20003: [.tooMany, .ok(worklogAnswer(seconds: 600))]])
    let clock = SkippingClock()

    let jira = try acmeJira(fake, clock: clock)

    let changed = try await jira.updateWorklog("20003", on: "ACM-412", seconds: 600, comment: "")

    #expect(changed.seconds == 600)
    #expect(clock.sleeps == [.seconds(2)])
}

@Test func `an answer to a write over 1 MiB is refused`() async {
    let big = Data(repeating: 0x20, count: JiraTracker.responseLimit + 1)
    let fake = FakeJira([worklogs412: [JiraAnswer(201, bytes: big)]])

    await #expect(throws: IssueTrackerError.unexpectedResponse) {
        try await acmeJira(fake).addWorklog(draft(), to: "ACM-412")
    }
}

// MARK: - Answers of the wrong shape

@Test(arguments: [
    worklogAnswer(id: "abc"), worklogAnswer(id: ""), worklogAnswer(id: "../1"), worklogAnswer(seconds: -60),
    #"{"timeSpentSeconds":60}"#, #"{"id":"20003"}"#, #"{"id":20003,"timeSpentSeconds":60}"#, "[]", "null", "<html>",
    worklogAnswer(comment: document(String(repeating: "a", count: TimeReview.commentLimit + 1))),
])
func `an answer of the wrong shape is refused`(answer: String) async throws {
    let fake = FakeJira([worklogs412: [JiraAnswer(201, answer)], worklog20003: [.ok(answer)]])
    let jira = try acmeJira(fake)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.addWorklog(draft(), to: "ACM-412") }
    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await jira.worklog("20003", on: "ACM-412") }
}

@Test func `a comment of exactly Jira's limit and a worklog of no seconds are still read`() async throws {
    let longest = String(repeating: "a", count: TimeReview.commentLimit)
    let fake = FakeJira([worklog20003: [.ok(worklogAnswer(seconds: 0, comment: document(longest)))]])

    let found = try await acmeJira(fake).worklog("20003", on: "ACM-412")

    #expect(found?.comment.utf16.count == TimeReview.commentLimit)
    #expect(found?.seconds == 0)
}
