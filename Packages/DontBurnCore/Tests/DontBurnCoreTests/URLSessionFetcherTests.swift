@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

/// Answers every request with no network. A request to a host starting with
/// `moved.`, or with the header `X-Stub: redirect`, gets a 302 to Globex's site
/// with the same path. With `X-Stub: silent` it gets no answer at all, and with
/// `X-Stub: plain` a response that is not HTTP. Any other gets a 200 with
/// `X-Stub-Bytes` bytes, in pieces of `X-Stub-Chunk` bytes when that is there,
/// and a Content-Length when `X-Stub-Length` is there. Each test uses a path of
/// its own, so tests that run at the same time never read each other's requests.
///
/// `@unchecked Sendable` because URL loading makes one instance per request
/// and calls it on its own queue. The only shared state is `seen` and
/// `arrivals`, each behind a mutex.
private final class StubSite: URLProtocol, @unchecked Sendable {
    /// Where a silent request on a path stands: an action waits for it, or it
    /// came before any action did.
    private enum Arrival {
        case awaited(@Sendable () -> Void)
        case arrived
    }

    /// The address of every request that reached the stub.
    static let seen = Mutex([URL]())
    private static let arrivals = Mutex([String: Arrival]())

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let client, let url = request.url else { return }
        Self.seen.withLock { $0.append(url) }
        let mode = url.host()?.hasPrefix("moved.") == true ? "redirect" : request.value(forHTTPHeaderField: "X-Stub")
        switch mode {
        case "silent":
            let action = Self.arrivals.withLock { arrivals -> (@Sendable () -> Void)? in
                guard case let .awaited(action) = arrivals[url.path()] else {
                    arrivals[url.path()] = .arrived
                    return nil
                }
                return action
            }
            action?()
            return
        case "plain":
            let answer = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 0, textEncodingName: nil)
            client.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        case "redirect":
            var other = URLComponents(url: url, resolvingAgainstBaseURL: false)
            other?.host = "globex.example"
            guard let target = other?.url,
                  let moved = HTTPURLResponse(
                      url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                      headerFields: ["Location": target.absoluteString],
                  )
            else { return client.urlProtocol(self, didFailWithError: URLError(.badURL)) }
            client.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: moved)
            client.urlProtocol(self, didReceive: moved, cacheStoragePolicy: .notAllowed)
        default:
            let count = request.value(forHTTPHeaderField: "X-Stub-Bytes").flatMap { Int($0) } ?? 0
            let chunk = request.value(forHTTPHeaderField: "X-Stub-Chunk").flatMap { Int($0) } ?? max(count, 1)
            let length = request.value(forHTTPHeaderField: "X-Stub-Length").map { ["Content-Length": $0] } ?? [:]
            guard let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: length)
            else { return client.urlProtocol(self, didFailWithError: URLError(.badURL)) }
            client.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            for start in stride(from: 0, to: count, by: chunk) {
                client.urlProtocol(self, didLoad: Data(repeating: 0x61, count: min(chunk, count - start)))
            }
        }
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// The requests of the test whose path is `path`.
    static func requests(on path: String) -> [URL] {
        seen.withLock { $0.filter { $0.path() == path } }
    }

    /// Runs `action` once a silent request on `path` reaches the stub: on the
    /// stub's own thread when the request comes later, and at once when it
    /// came already. Neither waits for a thread from Swift's shared pool, which
    /// the whole suite keeps busy for longer than a request's timeout.
    static func whenSilentRequestArrives(on path: String, _ action: @escaping @Sendable () -> Void) {
        let came = arrivals.withLock { arrivals in
            guard case .arrived = arrivals[path] else {
                arrivals[path] = .awaited(action)
                return false
            }
            return true
        }
        if came {
            action()
        }
    }
}

/// A configuration whose every request is answered by ``StubSite``.
private func stubbedConfiguration() -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubSite.self]
    return configuration
}

/// A fetcher whose every request is answered by ``StubSite``.
private func stubbedFetcher() -> URLSessionFetcher {
    URLSessionFetcher(configuration: stubbedConfiguration())
}

/// A request to Acme's site on a path of its own, with the stub's `headers`.
private func request(_ headers: [String: String]) throws -> URLRequest {
    let url = try #require(URL(string: "https://acme.example/rest/api/3/myself/\(UUID().uuidString)"))
    var request = URLRequest(url: url)
    for (name, value) in headers {
        request.setValue(value, forHTTPHeaderField: name)
    }
    request.setValue("Basic YWNtZQ==", forHTTPHeaderField: "Authorization")
    return request
}

/// What a fetch gives back: the body and the response.
private typealias Answer = (Data, HTTPURLResponse)

/// What `fetch` ends with, or nil when the test is cancelled first, such as by
/// its time limit. Awaiting `fetch` itself ignores that cancellation, so a
/// fetch that never ended would hang the test instead of failing it.
private func end(of fetch: Task<Answer, any Error>) async -> Result<Answer, any Error>? {
    let (ends, ending) = AsyncStream<Result<Answer, any Error>>.makeStream()
    Task { await ending.yield(fetch.result) }
    for await end in ends {
        return end
    }
    return nil
}

@Test func `a redirect is the answer, and the request never goes to the other host`() async throws {
    let asked = try request(["X-Stub": "redirect"])
    let path = try #require(asked.url?.path())

    let (data, response) = try await stubbedFetcher().fetch(asked, upTo: 1000)

    #expect(response.statusCode == 302)
    #expect(response.url?.host() == "acme.example")
    #expect(response.value(forHTTPHeaderField: "Location")?.hasPrefix("https://globex.example/") == true)
    #expect(data.isEmpty)
    #expect(StubSite.requests(on: path).map { $0.host() } == ["acme.example"])
}

@Test func `a body is read up to the limit`() async throws {
    let fetcher = stubbedFetcher()

    let (exact, response) = try await fetcher.fetch(request(["X-Stub-Bytes": "1000"]), upTo: 1000)
    let (short, _) = try await fetcher.fetch(request(["X-Stub-Bytes": "10", "X-Stub-Length": "10"]), upTo: 1000)

    #expect(response.statusCode == 200)
    #expect(exact == Data(repeating: 0x61, count: 1000))
    #expect(short.count == 10)
}

@Test(arguments: [1, 250])
func `a body is read up to the limit when it comes in pieces`(chunk: Int) async throws {
    let asked = try request(["X-Stub-Bytes": "1000", "X-Stub-Chunk": "\(chunk)"])

    let (data, _) = try await stubbedFetcher().fetch(asked, upTo: 1000)

    #expect(data == Data(repeating: 0x61, count: 1000))
}

@Test(arguments: [
    ["X-Stub-Bytes": "2000"], ["X-Stub-Bytes": "1001"], ["X-Stub-Bytes": "2000", "X-Stub-Length": "2000"],
    ["X-Stub-Bytes": "1001", "X-Stub-Chunk": "1"], ["X-Stub-Bytes": "1500", "X-Stub-Chunk": "300"],
])
func `a body over the limit is refused, with or without its length announced, whole or in pieces`(
    headers: [String: String],
) async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(headers)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await fetcher.fetch(asked, upTo: 1000) }
}

@Test func `an announced length over the limit is refused before the body is read`() async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(["X-Stub-Bytes": "0", "X-Stub-Length": "5000"])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await fetcher.fetch(asked, upTo: 1000) }
}

@Test func `a response that is not HTTP is refused`() async throws {
    let asked = try request(["X-Stub": "plain"])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await stubbedFetcher().fetch(asked, upTo: 1000) }
}

/// The `async` form of this method waited for a thread from Swift's shared
/// pool while the request's timeout ran, so a busy pool timed redirects out.
@Test func `a redirect is refused before the delegate method returns`() async throws {
    let session = URLSession(configuration: stubbedConfiguration())
    defer { session.invalidateAndCancel() }
    let asked = try request([:])
    let address = try #require(asked.url)
    let other = try #require(URL(string: "https://globex.example/rest/api/3/myself"))
    let moved = try #require(HTTPURLResponse(
        url: address, statusCode: 302, httpVersion: "HTTP/1.1",
        headerFields: ["Location": other.absoluteString],
    ))
    let (answers, answering) = AsyncStream<URLRequest?>.makeStream()

    AnswerReader(limit: 1000).urlSession(
        session, task: session.dataTask(with: asked), willPerformHTTPRedirection: moved,
        newRequest: URLRequest(url: other),
    ) { answering.yield($0) }
    // An answer given after this would be dropped.
    answering.finish()

    var given: [URLRequest?] = []
    for await answer in answers {
        given.append(answer)
    }
    #expect(given == [nil])
}

@Test(.timeLimit(.minutes(1)))
func `cancelling the caller cancels a request that has no answer yet`() async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(["X-Stub": "silent"])
    let path = try #require(asked.url?.path())

    // A task of its own, so the stub can cancel it once the request is out.
    let fetch = Task { try await fetcher.fetch(asked, upTo: 1000) }
    StubSite.whenSilentRequestArrives(on: path) { fetch.cancel() }

    let ended = await end(of: fetch)
    let error = #expect(throws: URLError.self) { try ended?.get() }
    #expect(error?.code == .cancelled)
}

@Test(.timeLimit(.minutes(1)))
func `a fetch from a task that is already cancelled is cancelled`() async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(["X-Stub": "silent"])

    let fetch = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await fetcher.fetch(asked, upTo: 1000)
    }

    let ended = await end(of: fetch)
    let error = #expect(throws: URLError.self) { try ended?.get() }
    #expect(error?.code == .cancelled)
}

/// URLSession can report a task cancelled before it starts as ended before
/// the fetch has started waiting on it. A reader that dropped that end left
/// the fetch waiting forever.
@Test(.timeLimit(.minutes(1)))
func `a request that ends before the fetch waits on it still ends the fetch, with its first result`() async throws {
    let session = URLSession(configuration: stubbedConfiguration())
    defer { session.invalidateAndCancel() }
    let task = try session.dataTask(with: request(["X-Stub": "silent"]))
    let reader = AnswerReader(limit: 1000)

    reader.urlSession(session, task: task, didCompleteWithError: URLError(.cancelled))
    reader.urlSession(session, task: task, didCompleteWithError: URLError(.timedOut))

    let reading = Task { try await withCheckedThrowingContinuation { reader.read(task, into: $0) } }

    let ended = await end(of: reading)
    #expect(throws: URLError(.cancelled)) { try ended?.get() }
}

@Test(arguments: [URLSessionConfiguration.ephemeral, .default])
func `the configuration passed in is left as it was`(configuration: URLSessionConfiguration) {
    let cookies = configuration.httpCookieStorage
    let cache = configuration.urlCache
    let credentials = configuration.urlCredentialStorage
    let setsCookies = configuration.httpShouldSetCookies
    let timeouts = (configuration.timeoutIntervalForRequest, configuration.timeoutIntervalForResource)

    _ = URLSessionFetcher(configuration: configuration, timeout: 5)

    #expect(cookies != nil)
    #expect(configuration.httpCookieStorage === cookies)
    #expect(configuration.urlCache === cache)
    #expect(configuration.urlCredentialStorage === credentials)
    #expect(configuration.httpShouldSetCookies == setsCookies)
    #expect(configuration.timeoutIntervalForRequest == timeouts.0)
    #expect(configuration.timeoutIntervalForResource == timeouts.1)
    #expect(timeouts.0 != 5)
}

@Test func `a Jira tracker on the fetcher takes a redirect as an answer it can't read`() async throws {
    let tracker = try JiraTracker(
        site: #require(URL(string: "https://moved.acme.example")), signIn: acmeSignIn, scope: nil,
        transport: stubbedFetcher(), clock: SkippingClock(),
    )

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await tracker.checkSignIn() }
    let seen = StubSite.seen.withLock { $0 }
    #expect(seen.filter { $0.host() == "moved.acme.example" }.map { $0.path() } == ["/rest/api/3/myself"])
    #expect(!seen.contains { $0.host() == "globex.example" })
}
