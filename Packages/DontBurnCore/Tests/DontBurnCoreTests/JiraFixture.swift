@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

/// Acme's made-up Jira site.
let acmeSite = URL(string: "https://acme.example")

/// A made-up sign-in to Acme's site. The email is joined here so the source holds no address.
let acmeSignIn = JiraSignIn(
    email: ["dev", "acme.example"].joined(separator: "@"), token: "acme-made-up-token-0001",
    site: "https://acme.example",
)

/// One answer of the fake Jira: a status, a body and its headers.
struct JiraAnswer {
    let status: Int
    let body: Data
    var headers: [String: String] = [:]

    init(_ status: Int, _ body: String, headers: [String: String] = [:]) {
        self.status = status
        self.body = Data(body.utf8)
        self.headers = headers
    }

    init(_ status: Int, bytes: Data) {
        self.status = status
        body = bytes
    }

    static func ok(_ body: String) -> JiraAnswer {
        JiraAnswer(200, body)
    }

    static let tooMany = JiraAnswer(429, #"{"errorMessages":["Rate limit exceeded."]}"#)
}

/// A transport that never reaches the network: each request takes the next
/// answer queued for its path, the last one repeating, or throws `failure`.
/// It keeps every request and the size limit it was asked for.
final class FakeJira: HTTPFetching {
    private struct State {
        var answers: [String: [JiraAnswer]]
        var requests: [URLRequest] = []
        var limits: [Int] = []
    }

    private let state: Mutex<State>
    private let failure: (any Error & Sendable)?

    init(_ answers: [String: [JiraAnswer]] = [:], failure: (any Error & Sendable)? = nil) {
        state = Mutex(State(answers: answers))
        self.failure = failure
    }

    var requests: [URLRequest] {
        state.withLock { $0.requests }
    }

    var limits: [Int] {
        state.withLock { $0.limits }
    }

    /// The paths asked for, in order.
    var paths: [String] {
        requests.compactMap { $0.url?.path() }
    }

    /// The value of query item `name` in each request, in order.
    func query(_ name: String) -> [String?] {
        requests.map { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
                .queryItems?.first { $0.name == name }?.value
        }
    }

    func fetch(_ request: URLRequest, upTo limit: Int) async throws -> (Data, HTTPURLResponse) {
        let answer = state.withLock { state -> JiraAnswer? in
            state.requests.append(request)
            state.limits.append(limit)
            let path = request.url?.path() ?? ""
            guard var queued = state.answers[path], let first = queued.first else { return nil }
            if queued.count > 1 {
                queued.removeFirst()
                state.answers[path] = queued
            }
            return first
        }
        if let failure {
            throw failure
        }
        guard let answer, let url = request.url,
              let response = HTTPURLResponse(
                  url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers,
              )
        else { throw URLError(.badServerResponse) }
        return (answer.body, response)
    }
}

/// A clock that never waits: each sleep moves its time on at once and is kept.
final class SkippingClock: Clock {
    struct Instant: InstantProtocol {
        let offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private let state = Mutex((now: Instant(offset: .zero), sleeps: [Duration]()))

    var now: Instant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// How long each sleep asked for, in order.
    var sleeps: [Duration] {
        state.withLock { $0.sleeps }
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        state.withLock { state in
            state.sleeps.append(state.now.duration(to: deadline))
            state.now = deadline
        }
    }
}

/// Acme's Jira at `acmeSite` with the made-up sign-in, answered by `fake`.
func acmeJira(_ fake: FakeJira, scope: String? = nil, clock: SkippingClock = SkippingClock()) throws -> JiraTracker {
    try JiraTracker(site: #require(acmeSite), signIn: acmeSignIn, scope: scope, transport: fake, clock: clock)
}

/// Answers in the shapes of Atlassian's REST v3 examples, with made-up Acme data.
enum Acme {
    static let myselfPath = "/rest/api/3/myself"
    static let searchPath = "/rest/api/3/search/jql"
    static let projectsPath = "/rest/api/3/project/search"

    static func issuePath(_ key: String) -> String {
        "/rest/api/3/issue/\(key)"
    }

    static let myself = """
    {"self":"https://acme.example/rest/api/3/user?accountId=acme-0001","accountId":"acme-0001",\
    "accountType":"atlassian","displayName":"Acme Developer","active":true,"timeZone":"UTC"}
    """

    static func issue(_ key: String, _ summary: String) -> String {
        """
        {"expand":"renderedFields,names,schema","id":"10412",\
        "self":"https://acme.example/rest/api/3/issue/10412","key":"\(key)","fields":{"summary":"\(summary)"}}
        """
    }

    static func search(_ issues: [String], isLast: Bool = true) -> String {
        #"{"issues":[\#(issues.joined(separator: ","))],"isLast":\#(isLast)}"#
    }

    static func projects(_ values: [(String, String)], isLast: Bool?) -> String {
        let items = values.enumerated().map { index, project in
            #"{"id":"\#(10000 + index)","key":"\#(project.0)","name":"\#(project.1)","projectTypeKey":"software"}"#
        }
        let last = isLast.map { #""isLast":\#($0),"# } ?? ""
        let start = #"{"self":"https://acme.example/rest/api/3/project/search","maxResults":100,"#
        return start + #"\#(last)"values":[\#(items.joined(separator: ","))]}"#
    }

    static let checkout = issue("ACM-412", "Checkout button stays disabled")
    static let rounding = issue("ACM-415", "Currency rounding on invoices")
    static let notFound = JiraAnswer(
        404, #"{"errorMessages":["Issue does not exist or you do not have permission to see it."],"errors":{}}"#,
    )
}
