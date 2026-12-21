import Foundation
import Synchronization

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
        session = URLSession(configuration: configuration)
    }

    deinit {
        // The system keeps a session and its connections until it is invalidated.
        session.invalidateAndCancel()
    }

    /// The body and the response that `request` gets, read only up to `limit` bytes.
    ///
    /// Cancelling the calling task cancels the request, which then throws
    /// `URLError(.cancelled)`.
    public func fetch(_ request: URLRequest, upTo limit: Int) async throws -> (Data, HTTPURLResponse) {
        let task = session.dataTask(with: request)
        let reader = AnswerReader(limit: limit)
        task.delegate = reader
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { reader.read(task, into: $0) }
        } onCancel: {
            task.cancel()
        }
    }
}

/// Reads one request's answer on the session's delegate queue. It follows no
/// redirect, so the redirect itself is the answer, and it stops at the limit.
///
/// The answer is read here, not with `bytes(for:)` or an `async` delegate
/// method, because those wait for a thread from Swift's shared pool while the
/// request's timeouts run, so a busy pool made an answered request time out.
/// Here the request ends before the caller needs a thread.
final class AnswerReader: NSObject, URLSessionDataDelegate, Sendable {
    private struct Reading {
        var continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>?
        /// The first result, kept because a task cancelled before it starts
        /// can complete before `read(_:into:)` has a continuation to resume.
        var result: Result<(Data, HTTPURLResponse), any Error>?
        var response: HTTPURLResponse?
        var data = Data()
    }

    private let limit: Int
    private let reading = Mutex(Reading())

    init(limit: Int) {
        self.limit = limit
    }

    /// Starts `task`, whose delegate this is, and resumes `continuation` once,
    /// when the answer is read or the task fails, or at once when it has
    /// already ended.
    func read(_ task: URLSessionTask, into continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>) {
        let ended = reading.withLock { reading in
            if reading.result == nil {
                reading.continuation = continuation
            }
            return reading.result
        }
        if let ended {
            continuation.resume(with: ended)
        } else {
            task.resume()
        }
    }

    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void,
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _: URLSession, dataTask _: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void,
    ) {
        guard let response = response as? HTTPURLResponse, response.expectedContentLength <= Int64(limit) else {
            finish(.failure(IssueTrackerError.unexpectedResponse))
            return completionHandler(.cancel)
        }
        reading.withLock { $0.response = response }
        completionHandler(.allow)
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let fits = reading.withLock { reading in
            guard reading.data.count + data.count <= limit else { return false }
            reading.data.append(data)
            return true
        }
        guard !fits else { return }
        finish(.failure(IssueTrackerError.unexpectedResponse))
        dataTask.cancel()
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let answer = reading.withLock { reading in reading.response.map { (reading.data, $0) } }
        if let error {
            finish(.failure(error))
        } else if let answer {
            finish(.success(answer))
        } else {
            // Done with neither a response nor an error, which a session should never report.
            finish(.failure(IssueTrackerError.unexpectedResponse))
        }
    }

    /// Ends the fetch with `result` unless it has a result already, and resumes
    /// it now when `read(_:into:)` is waiting.
    private func finish(_ result: Result<(Data, HTTPURLResponse), any Error>) {
        let waiting = reading.withLock { reading in
            let first = reading.result == nil
            if first {
                reading.result = result
            }
            return first ? reading.continuation.take() : nil
        }
        waiting?.resume(with: result)
    }
}
