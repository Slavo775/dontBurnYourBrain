import Foundation

/// The address of a Jira Cloud site, as the user types or pastes it.
///
/// The value is input from the user, and later from sync, so its size and
/// shape are checked before it is used.
public enum JiraSite {
    /// The longest address that is read at all.
    static let maximumLength = 2048
    /// The hosts that may be reached over plain `http`, so a stand-in on this
    /// Mac works. Every other host needs `https`.
    static let loopbackHosts: Set = ["127.0.0.1", "[::1]", "localhost"]

    /// The root of the site `raw` names, such as `https://acme.atlassian.net`,
    /// or `nil` when it is not a site address the app talks to.
    ///
    /// An address without a scheme is taken as `https`. Only `https` is
    /// accepted, and plain `http` only for a loopback host. A user name or a
    /// password in it is refused. The path, the query and the fragment are
    /// dropped, and the scheme and the host are lowercased.
    public static func address(from raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1 ... maximumLength).contains(text.utf8.count),
              !text.holdsSpaceOrControl,
              let parsed = URLComponents(string: text.contains("://") ? text : "https://\(text)"),
              let scheme = parsed.scheme?.lowercased(),
              let host = parsed.percentEncodedHost?.lowercased(), !host.isEmpty,
              parsed.user == nil, parsed.password == nil,
              scheme == "https" || (scheme == "http" && loopbackHosts.contains(host))
        else { return nil }
        var root = URLComponents()
        root.scheme = scheme
        root.percentEncodedHost = host
        root.port = parsed.port == (scheme == "https" ? 443 : 80) ? nil : parsed.port
        return root.url
    }
}

extension String {
    /// Whether the text holds whitespace or a control character.
    var holdsSpaceOrControl: Bool {
        unicodeScalars.contains { $0.properties.isWhitespace || $0.value < 0x20 || $0.value == 0x7F }
    }
}

/// The email and the API token that sign in to a Jira Cloud site, and the
/// site they are for.
///
/// They are kept together in the account's one Keychain item, never in the
/// store. Its descriptions show none of them.
public struct JiraSignIn: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The email of the Atlassian account.
    public let email: String
    /// The API token of the Atlassian account.
    public let token: String
    /// The root of the only site the token may be sent to, or `nil` in an
    /// item kept before sites were, see ``TrackerAccountRoster/tracker(for:scope:trelloAddress:transport:clock:)``.
    public internal(set) var site: String?

    /// The sign-in of `email` with `token` to the site at `site`.
    public init(email: String, token: String, site: String? = nil) {
        self.email = email
        self.token = token
        self.site = site
    }

    /// A description that holds neither the email nor the token.
    public var description: String {
        "JiraSignIn(redacted)"
    }

    /// A description that holds neither the email nor the token.
    public var debugDescription: String {
        description
    }
}

/// A Jira Cloud site, reached through its REST API version 3 with Basic
/// authentication: the email and an API token.
///
/// Every request has a timeout, and is sent only when a method is called. A
/// `429` is tried again after the wait Jira asks for, at most three times and
/// never longer than ``maximumWait`` at once, for reads and worklog changes
/// alike. Every answer is limited in size and decoded into the fields the app
/// reads before it is used.
public struct JiraTracker: IssueTracking {
    /// The longest answer that is read, in bytes.
    static let responseLimit = 1 << 20
    /// The most issues one list or search returns.
    static let pageSize = 50
    /// The most pages of projects that are read: 1000 projects.
    static let maximumProjectPages = 10
    /// How often a `429` is tried again.
    static let maximumRetries = 3
    /// The longest wait before a try again, in seconds. Jira asking for more gives up at once.
    static let maximumWait = 10
    /// The timeout of each request, in seconds.
    static let timeout: TimeInterval = 15

    /// What Jira can do here.
    public let capabilities = TrackerKind.jira.capabilities

    private let site: URL
    private let signIn: JiraSignIn
    private let scope: String?
    private let transport: any HTTPFetching
    private let clock: any Clock<Duration>

    /// The Jira site at `site`, a root as ``JiraSite/address(from:)`` gives it,
    /// signed in with `signIn`. Listing and search stay in the Jira project
    /// `scope`, or reach every project with `nil`. Requests go through
    /// `transport`, and the waits after a `429` run on `clock`.
    public init(
        site: URL, signIn: JiraSignIn, scope: String?, transport: any HTTPFetching, clock: any Clock<Duration>,
    ) {
        self.site = site
        self.signIn = signIn
        self.scope = scope
        self.transport = transport
        self.clock = clock
    }

    /// Asks Jira who is signed in, which fails unless the email and the token fit.
    public func checkSignIn() async throws {
        let user: JiraUser = try await answer("/rest/api/3/myself")
        guard !user.accountId.isEmpty else { throw IssueTrackerError.unexpectedResponse }
    }

    /// The projects the account can see, by key, as many as ``maximumProjectPages`` pages hold.
    public func scopes() async throws -> [TrackerScope] {
        var scopes: [TrackerScope] = []
        // A pop-up of more than 1000 is no use. A site with more needs a search field instead.
        for _ in 0 ..< Self.maximumProjectPages {
            let page: JiraProjectPage = try await answer("/rest/api/3/project/search", [
                URLQueryItem(name: "startAt", value: String(scopes.count)),
                URLQueryItem(name: "maxResults", value: "100"),
                URLQueryItem(name: "orderBy", value: "key"),
            ])
            guard page.values.count <= 100 else { throw IssueTrackerError.unexpectedResponse }
            scopes += try page.values.map { project in
                guard Self.isProjectKey(project.key), project.name.utf8.count <= 1024 else {
                    throw IssueTrackerError.unexpectedResponse
                }
                return TrackerScope(id: project.key, name: project.name)
            }
            if (page.isLast ?? true) || page.values.isEmpty {
                break
            }
        }
        return scopes
    }

    /// The open issues assigned to the user, in the scope if there is one, last updated first.
    public func myIssues() async throws -> [Issue] {
        try await issues(matching: "assignee = currentUser() AND statusCategory != Done")
    }

    /// The issues whose text holds the words of `text`, in the scope if there
    /// is one, last updated first. A key or an issue's address on the site
    /// finds that issue alone, in any scope. Text with no letters or digits
    /// finds none, and sends nothing.
    public func search(_ text: String) async throws -> [Issue] {
        if let key = issueKey(in: text) {
            return try await issue(key: key).map { [$0] } ?? []
        }
        let words = Self.searchWords(text)
        guard !words.isEmpty else { return [] }
        return try await issues(matching: "text ~ \(Self.jqlString(words))")
    }

    /// The issue whose key, in any case, or address on this site is
    /// `reference`, or `nil` when there is none or the account cannot see it.
    /// Anything else is `nil` too, and sends nothing.
    public func issue(for reference: String) async throws -> Issue? {
        guard let key = issueKey(in: reference) else { return nil }
        return try await issue(key: key)
    }

    /// Whether `reference` is a key, or an issue's address on this site,
    /// which ``issue(for:)`` asks Jira about. Anything else it cannot tell.
    public func canLookUp(_ reference: String) -> Bool {
        issueKey(in: reference) != nil
    }

    // MARK: - References

    /// The key `reference` names: a key in any case, or the address of an
    /// issue on this site, as `/browse/<key>` or with `selectedIssue=<key>`.
    func issueKey(in reference: String) -> String? {
        let text = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= JiraSite.maximumLength else { return nil }
        if let key = Self.issueKey(text) {
            return key
        }
        guard text.contains("://"), JiraSite.address(from: text) == site,
              let address = URLComponents(string: text)
        else { return nil }
        let path = address.path.split(separator: "/")
        if path.count == 2, path[0] == "browse", let key = Self.issueKey(String(path[1])) {
            return key
        }
        return address.queryItems?.first { $0.name == "selectedIssue" }?.value.flatMap(Self.issueKey)
    }

    /// `text` in capitals when it is an issue key, such as `ACM-412`, otherwise `nil`.
    static func issueKey(_ text: String) -> String? {
        let key = text.uppercased()
        guard key.utf8.count <= 64, key.wholeMatch(of: /[A-Z][A-Z0-9_]*-[1-9][0-9]*/) != nil else { return nil }
        return key
    }

    /// Whether `text` is a Jira project key, such as `ACM`.
    static func isProjectKey(_ text: String) -> Bool {
        text.utf8.count <= 64 && text.wholeMatch(of: /[A-Z][A-Z0-9_]*/) != nil
    }

    // MARK: - JQL

    /// The words of `text` for a text search, at most 20 and 200 characters:
    /// its letters and digits, as Jira's index keeps no other characters.
    static func searchWords(_ text: String) -> String {
        String(text.split { !$0.isLetter && !$0.isNumber }.prefix(20).joined(separator: " ").prefix(200))
    }

    /// `text` as a JQL string in double quotes: its quotes and backslashes
    /// escaped, and its control characters dropped, so it can end nothing early.
    static func jqlString(_ text: String) -> String {
        var quoted = "\""
        for scalar in text.unicodeScalars where scalar.value >= 0x20 && scalar.value != 0x7F {
            if scalar == "\"" || scalar == "\\" {
                quoted.unicodeScalars.append("\\")
            }
            quoted.unicodeScalars.append(scalar)
        }
        return quoted + "\""
    }

    private func issues(matching condition: String) async throws -> [Issue] {
        let scoped = scope.map { "\(condition) AND project = \(Self.jqlString($0))" } ?? condition
        let page: JiraSearchPage = try await answer("/rest/api/3/search/jql", [
            URLQueryItem(name: "jql", value: "\(scoped) ORDER BY updated DESC"),
            URLQueryItem(name: "fields", value: "summary"),
            URLQueryItem(name: "maxResults", value: String(Self.pageSize)),
        ])
        guard page.issues.count <= Self.pageSize else { throw IssueTrackerError.unexpectedResponse }
        return try page.issues.map(issue(from:))
    }

    private func issue(key: String) async throws -> Issue? {
        do {
            // `key` matched ``issueKey(_:)``: capitals, digits, `_` and one `-`, so it is one path segment.
            let found: JiraIssue = try await answer("/rest/api/3/issue/\(key)", [
                URLQueryItem(name: "fields", value: "summary"),
            ])
            return try issue(from: found)
        } catch IssueTrackerError.notFound {
            // Jira answers 404 both for no such issue and for one the account cannot see.
            return nil
        }
    }

    private func issue(from found: JiraIssue) throws -> Issue {
        guard Self.issueKey(found.key) == found.key, found.fields.summary.utf8.count <= 1024 else {
            throw IssueTrackerError.unexpectedResponse
        }
        return Issue(
            trackerKind: .jira, key: found.key, title: found.fields.summary,
            webAddress: site.appending(path: "browse/\(found.key)"),
        )
    }

    // MARK: - Requests

    /// The answer to a `method` of `path` with `query` and `body`, a GET with
    /// none by default, decoded, or the error its status means.
    func answer<Answer: Decodable>(
        _ path: String, _ query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil,
    ) async throws -> Answer {
        let data = try await data(path, query, method: method, body: body)
        do {
            return try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw IssueTrackerError.unexpectedResponse
        }
    }

    /// The body of the answer to a `method` of `path` with `query` and
    /// `body`, or the error its status means.
    func data(
        _ path: String, _ query: [URLQueryItem] = [], method: String = "GET", body: Data? = nil,
    ) async throws -> Data {
        var request = try request(path, query)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, status) = try await exchange(request)
        switch status {
        case 200 ..< 300: return data
        case 401: throw IssueTrackerError.signInRefused
        case 403: throw IssueTrackerError.noPermission
        case 404: throw IssueTrackerError.notFound
        // JQL that names a project the account cannot see is refused as invalid.
        case 400 where scope != nil && path.hasSuffix("/search/jql"): throw IssueTrackerError.scopeNotVisible
        // Jira answers a worklog change the account may not make with 400, not 403.
        case 400 where method != "GET": throw IssueTrackerError.noPermission
        default: throw IssueTrackerError.unexpectedResponse
        }
    }

    private func request(_ path: String, _ query: [URLQueryItem]) throws -> URLRequest {
        guard var components = URLComponents(url: site, resolvingAgainstBaseURL: false) else {
            throw IssueTrackerError.unexpectedResponse
        }
        components.path = path
        components.queryItems = query.isEmpty ? nil : query
        // URLComponents leaves a plus as it is, which a server may read as a space.
        let encodedQuery = components.percentEncodedQuery
        components.percentEncodedQuery = encodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw IssueTrackerError.unexpectedResponse }
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        let credentials = Data("\(signIn.email):\(signIn.token)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// The body and status `request` gets, tried again after each `429` as
    /// ``retryDelay(afterTry:retryAfter:)`` says.
    private func exchange(_ request: URLRequest) async throws -> (Data, Int) {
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
            let (data, response) = try await transport.fetch(request, upTo: Self.responseLimit)
            guard data.count <= Self.responseLimit else { throw IssueTrackerError.unexpectedResponse }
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
}

// The fields of Jira's answers that the app reads. Every other field is left out.

struct JiraUser: Decodable {
    let accountId: String
}

private struct JiraIssue: Decodable {
    struct Fields: Decodable {
        let summary: String
    }

    let key: String
    let fields: Fields
}

private struct JiraSearchPage: Decodable {
    let issues: [JiraIssue]
}

private struct JiraProjectPage: Decodable {
    struct Project: Decodable {
        let key: String
        let name: String
    }

    let isLast: Bool?
    let values: [Project]
}
