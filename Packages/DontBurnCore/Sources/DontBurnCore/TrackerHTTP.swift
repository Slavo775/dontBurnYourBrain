import Foundation

/// The one way a tracker's adapter reaches its server over HTTP: how a
/// request looks, how long it waits, what a `429` and a failed request mean,
/// and how much of an answer is read. The adapter adds its own
/// `Authorization` header and says what every other status means.
struct TrackerHTTP: Sendable {
    /// How often a `429` is tried again.
    static let maximumRetries = 3
    /// The longest wait before a try again, in seconds. A tracker asking for more is given up at once.
    static let maximumWait = 10
    /// The timeout of each request, in seconds.
    static let timeout: TimeInterval = 15

    /// Sends the requests, or answers them in a test.
    let transport: any HTTPFetching
    /// What the waits after a `429` run on.
    let clock: any Clock<Duration>
    /// The longest answer that is read, in bytes.
    let responseLimit: Int

    /// A GET of `address` that asks for JSON and carries `authorization` in
    /// its header, so no secret is ever part of an address. Throws
    /// ``IssueTrackerError/unexpectedResponse`` for an address that is none.
    static func request(to address: URLComponents?, authorization: String) throws -> URLRequest {
        var address = address
        // URLComponents leaves a plus as it is, which a server may read as a space.
        let encodedQuery = address?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        address?.percentEncodedQuery = encodedQuery
        guard let url = address?.url else { throw IssueTrackerError.unexpectedResponse }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// The body and the status `request` gets, tried again after each `429`
    /// as ``retryDelay(afterTry:retryAfter:)`` says.
    ///
    /// Throws ``IssueTrackerError/busy`` once it is given up, and
    /// ``IssueTrackerError/unexpectedResponse`` for an answer longer than
    /// ``responseLimit``. A request with no answer throws
    /// ``IssueTrackerError/unreachable``, or, when it was not a GET and may
    /// have reached the tracker, ``IssueTrackerError/noAnswer``.
    func exchange(_ request: URLRequest) async throws -> (Data, Int) {
        var tries = 0
        while true {
            let (data, response) = try await send(request)
            guard response.statusCode == 429 else { return (data, response.statusCode) }
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After")
            guard let delay = Self.retryDelay(afterTry: tries, retryAfter: retryAfter) else {
                throw IssueTrackerError.busy
            }
            try await clock.sleep(for: delay)
            tries += 1
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await transport.fetch(request, upTo: responseLimit)
            guard data.count <= responseLimit else { throw IssueTrackerError.unexpectedResponse }
            return (data, response)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError where request.httpMethod != "GET" && !Self.sentNothing(error.code) {
            throw IssueTrackerError.noAnswer
        } catch is URLError {
            throw IssueTrackerError.unreachable
        }
    }

    /// How long to wait before trying again after the `tries`th `429`, or
    /// `nil` to give up: 2, 4 and 8 seconds, or longer when `Retry-After`
    /// asks for it in whole seconds, and never more than ``maximumWait``.
    static func retryDelay(afterTry tries: Int, retryAfter: String?) -> Duration? {
        guard (0 ..< maximumRetries).contains(tries) else { return nil }
        let asked = retryAfter.flatMap { $0.utf8.count <= 6 ? Int($0.trimmingCharacters(in: .whitespaces)) : nil }
        let seconds = max(asked ?? 0, 2 << tries)
        return seconds <= maximumWait ? .seconds(seconds) : nil
    }

    /// Whether a request that failed with `code` never reached the tracker:
    /// no network, no such host, no connection or no secure one. Any other
    /// failure, such as a timeout or a dropped connection, may come after the
    /// tracker took the request.
    static func sentNothing(_ code: URLError.Code) -> Bool {
        let beforeSending: Set<URLError.Code> = [
            .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
            .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
            .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection, .internationalRoamingOff,
            .dataNotAllowed,
        ]
        return beforeSending.contains(code)
    }
}
