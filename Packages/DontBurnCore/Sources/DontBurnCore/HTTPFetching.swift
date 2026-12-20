import Foundation

/// Sends one HTTP request and reads its answer, so an adapter can be fed
/// recorded answers with no network.
public protocol HTTPFetching: Sendable {
    /// The body and the response that `request` gets.
    ///
    /// Throws ``IssueTrackerError/unexpectedResponse`` when the body is longer
    /// than `limit` bytes, and the system's `URLError` when the request fails.
    func fetch(_ request: URLRequest, upTo limit: Int) async throws -> (Data, HTTPURLResponse)
}

/// Sends requests with a session that keeps no cookies, no cache and no
/// credentials, and follows no redirect, so a sign-in header never reaches
/// another host.
public final class URLSessionFetcher: HTTPFetching {
    private let session: URLSession

    /// A fetcher on a copy of `configuration` that gives up on a request after
    /// `timeout` seconds without data, and after twice that in all.
    ///
    /// The copy keeps no cookies, cache or credentials, whatever
    /// `configuration` says. A test passes one whose `protocolClasses` answer
    /// with no network.
    public init(configuration: URLSessionConfiguration = .ephemeral, timeout: TimeInterval = 15) {
        // A copy, so the caller's configuration is not changed.
        let configuration = (configuration.copy() as? URLSessionConfiguration) ?? .ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        session = URLSession(configuration: configuration, delegate: RedirectRefuser(), delegateQueue: nil)
    }

    deinit {
        // The session keeps its delegate until it is invalidated.
        session.invalidateAndCancel()
    }

    /// The body and the response that `request` gets, read only up to `limit` bytes.
    public func fetch(_ request: URLRequest, upTo limit: Int) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.expectedContentLength <= Int64(limit) else {
            bytes.task.cancel()
            throw IssueTrackerError.unexpectedResponse
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else {
                bytes.task.cancel()
                throw IssueTrackerError.unexpectedResponse
            }
            data.append(byte)
        }
        return (data, response)
    }
}

/// Answers every redirect with no new request, so the redirect itself is the answer.
///
/// It answers before it returns, through the completion handler. The `async`
/// form runs as a task on Swift's shared thread pool, and the session holds the
/// redirect back until it answers while the request's timeout runs, so a busy
/// pool made a redirect time out.
final class RedirectRefuser: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void,
    ) {
        completionHandler(nil)
    }
}
