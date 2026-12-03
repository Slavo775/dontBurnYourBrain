@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

/// Answers every request with no network. A request to a host starting with
/// `moved.`, or with the header `X-Stub: redirect`, gets a 302 to Globex's site
/// with the same path. Any other gets a 200 with `X-Stub-Bytes` bytes, and a
/// Content-Length when `X-Stub-Length` is there. Each test uses a path of its own, so tests that
/// run at the same time never read each other's requests.
///
/// `@unchecked Sendable` because URL loading makes one instance per request
/// and calls it on its own queue. The only shared state is `seen`, behind a mutex.
private final class StubSite: URLProtocol, @unchecked Sendable {
    /// The address of every request that reached the stub.
    static let seen = Mutex([URL]())

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let client, let url = request.url else { return }
        Self.seen.withLock { $0.append(url) }
        if request.value(forHTTPHeaderField: "X-Stub") == "redirect" || url.host()?.hasPrefix("moved.") == true {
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
        } else {
            let count = request.value(forHTTPHeaderField: "X-Stub-Bytes").flatMap { Int($0) } ?? 0
            let length = request.value(forHTTPHeaderField: "X-Stub-Length").map { ["Content-Length": $0] } ?? [:]
            guard let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: length)
            else { return client.urlProtocol(self, didFailWithError: URLError(.badURL)) }
            client.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: Data(repeating: 0x61, count: count))
        }
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// The requests of the test whose path is `path`.
    static func requests(on path: String) -> [URL] {
        seen.withLock { $0.filter { $0.path() == path } }
    }
}

/// A fetcher whose every request is answered by ``StubSite``.
private func stubbedFetcher() -> URLSessionFetcher {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubSite.self]
    return URLSessionFetcher(configuration: configuration)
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

@Test(arguments: [
    ["X-Stub-Bytes": "2000"], ["X-Stub-Bytes": "1001"], ["X-Stub-Bytes": "2000", "X-Stub-Length": "2000"],
])
func `a body over the limit is refused, with or without its length announced`(headers: [String: String]) async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(headers)

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await fetcher.fetch(asked, upTo: 1000) }
}

@Test func `an announced length over the limit is refused before the body is read`() async throws {
    let fetcher = stubbedFetcher()
    let asked = try request(["X-Stub-Bytes": "0", "X-Stub-Length": "5000"])

    await #expect(throws: IssueTrackerError.unexpectedResponse) { try await fetcher.fetch(asked, upTo: 1000) }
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
