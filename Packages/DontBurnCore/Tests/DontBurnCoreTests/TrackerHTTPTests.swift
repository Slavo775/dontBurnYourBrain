@testable import DontBurnCore
import Foundation
import Testing

// Card #265: the one HTTP layer every tracker's adapter sends its requests
// through, on a clock that never waits. How long each wait is, is tested
// with Jira's rules.

private let path = "/thing"

/// The layer over `fake`, which reads at most `limit` bytes of an answer.
private func layer(
    _ fake: FakeJira, clock: SkippingClock = SkippingClock(), limit: Int = 100,
) -> TrackerHTTP {
    TrackerHTTP(transport: fake, clock: clock, responseLimit: limit)
}

/// A `method` of `path` on Acme's site.
private func request(_ method: String = "GET", query: [URLQueryItem]? = nil) throws -> URLRequest {
    var address = URLComponents(string: "https://acme.example")
    address?.path = path
    address?.queryItems = query
    var request = try TrackerHTTP.request(to: address, authorization: "Basic made-up")
    request.httpMethod = method
    return request
}

@Test func `a request asks for JSON, carries its sign-in in the header alone, and keeps a plus a plus`() throws {
    let request = try request(query: [URLQueryItem(name: "text", value: "c++ & more")])

    #expect(request.url?.absoluteString == "https://acme.example/thing?text=c%2B%2B%20%26%20more")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic made-up")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    #expect(request.timeoutInterval == 15)
    #expect(throws: IssueTrackerError.unexpectedResponse) {
        try TrackerHTTP.request(to: nil, authorization: "Basic made-up")
    }
}

@Test func `a busy tracker is asked again after 2 seconds, or its longer Retry-After, until it answers`() async throws {
    let fake = FakeJira([path: [
        .tooMany, JiraAnswer(429, "", headers: ["Retry-After": "7"]), .ok("done"),
    ]])
    let clock = SkippingClock()

    let (data, status) = try await layer(fake, clock: clock).exchange(request())

    #expect(String(bytes: data, encoding: .utf8) == "done")
    #expect(status == 200)
    #expect(clock.sleeps == [.seconds(2), .seconds(7)])
    #expect(fake.paths == [path, path, path])
}

@Test(arguments: ["GET", "POST"])
func `a tracker that stays busy is given up after three more tries, a write as a read`(method: String) async {
    let fake = FakeJira([path: [.tooMany]])
    let clock = SkippingClock()

    // A write a tracker was too busy for was not taken, so it is safe to send again.
    await #expect(throws: IssueTrackerError.busy) {
        _ = try await layer(fake, clock: clock).exchange(request(method))
    }

    #expect(clock.sleeps == [.seconds(2), .seconds(4), .seconds(8)])
    #expect(fake.requests.count == 4)
}

@Test func `a tracker that asks for a wait of more than 10 seconds is given up at once`() async {
    let fake = FakeJira([path: [JiraAnswer(429, "", headers: ["Retry-After": "11"])]])
    let clock = SkippingClock()

    await #expect(throws: IssueTrackerError.busy) { _ = try await layer(fake, clock: clock).exchange(request()) }

    #expect(clock.sleeps.isEmpty)
    #expect(fake.requests.count == 1)
}

@Test(arguments: [400, 401, 403, 404, 500, 503])
func `every other status goes to the adapter as it is, once`(status: Int) async throws {
    let fake = FakeJira([path: [JiraAnswer(status, "why")]])

    let (data, answered) = try await layer(fake).exchange(request())

    #expect(answered == status)
    #expect(String(bytes: data, encoding: .utf8) == "why")
    #expect(fake.requests.count == 1)
}

@Test func `an answer longer than the layer's limit is refused, and one of exactly that length is read`() async throws {
    let fits = FakeJira([path: [JiraAnswer(200, bytes: Data(count: 8))]])
    let tooLong = FakeJira([path: [JiraAnswer(200, bytes: Data(count: 9))]])

    let (data, _) = try await layer(fits, limit: 8).exchange(request())

    #expect(data.count == 8)
    #expect(fits.limits == [8])
    await #expect(throws: IssueTrackerError.unexpectedResponse) {
        _ = try await layer(tooLong, limit: 8).exchange(request())
    }
}

/// The non-GET rule: only a write may have changed something before its answer was lost.
@Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .badServerResponse])
func `a lost answer to a read is unreachable, and to any write unanswered`(code: URLError.Code) async {
    let http = layer(FakeJira(failure: URLError(code)))

    await #expect(throws: IssueTrackerError.unreachable) { _ = try await http.exchange(request()) }
    for method in ["POST", "PUT", "DELETE"] {
        await #expect(throws: IssueTrackerError.noAnswer) { _ = try await http.exchange(request(method)) }
    }
}

@Test(arguments: [
    URLError.Code.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .secureConnectionFailed,
])
func `a write that never left this Mac is unreachable, as a read is`(code: URLError.Code) async {
    let http = layer(FakeJira(failure: URLError(code)))

    for method in ["GET", "POST", "PUT", "DELETE"] {
        await #expect(throws: IssueTrackerError.unreachable) { _ = try await http.exchange(request(method)) }
    }
}

@Test func `a cancelled request is a cancellation, not a failure of the tracker`() async {
    let http = layer(FakeJira(failure: URLError(.cancelled)))

    for method in ["GET", "POST"] {
        await #expect(throws: CancellationError.self) { _ = try await http.exchange(request(method)) }
    }
}
