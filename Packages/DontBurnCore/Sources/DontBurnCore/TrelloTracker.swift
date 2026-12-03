import Foundation

/// The API key of a Trello Power-Up and a member's token for it, which sign
/// in to Trello.
///
/// Both are kept together in the account's one Keychain item, never in the
/// store. Its descriptions show neither.
public struct TrelloSignIn: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The API key of the Power-Up the user registered.
    public let key: String
    /// The token the member gave that key.
    public let token: String

    /// The sign-in with `key` and `token`.
    public init(key: String, token: String) {
        self.key = key
        self.token = token
    }

    /// A description that holds neither the key nor the token.
    public var description: String {
        "TrelloSignIn(redacted)"
    }

    /// A description that holds neither the key nor the token.
    public var debugDescription: String {
        description
    }
}

/// Trello, reached through its REST API with a key and a read-only token.
///
/// It lists the open cards in open lists that the member is on, searches
/// cards, looks one up by its number on the board, its short link or its
/// address, and lists the member's open boards as its scopes. It keeps no
/// time. With a board, listing, search and lookup by number stay on that
/// board. Without one, listing and search span the member's boards, and a
/// number alone finds nothing.
///
/// Every request has a timeout, and is sent only when a method is called.
/// The key and the token travel only in the `Authorization` header. A `429`
/// is tried again as Jira's is, see ``JiraTracker``, because Trello's limits
/// reset every 10 seconds, which those waits span. Every answer is limited in
/// size, and an item of the wrong shape drops only itself.
public struct TrelloTracker: IssueTracking {
    /// Trello's API address.
    public static let defaultAddress = "https://api.trello.com"
    /// The longest answer that is read, in bytes. A lookup by number reads a whole board's open cards.
    static let responseLimit = 4 << 20
    /// The timeout of each request, in seconds.
    static let timeout: TimeInterval = 15
    /// The card fields every request asks for.
    static let cardFields = "idShort,name,shortLink,idBoard,closed"
    /// The longest key or token that is accepted. Trello's are about 32 and 76 characters.
    static let maximumSignInLength = 256

    /// What Trello can do here: everything but keep time.
    public let capabilities: Set<TrackerCapability> = [.listMyIssues, .search, .lookUp, .linkTime, .listScopes]

    private let address: URL
    private let signIn: TrelloSignIn
    private let board: String?
    private let transport: any HTTPFetching
    private let clock: any Clock<Duration>

    /// Trello at `address`, signed in with `signIn`, on `board` or on none
    /// with `nil`. Requests go through `transport`, and the waits after a
    /// `429` run on `clock`.
    ///
    /// The address follows a Jira site's rule, ``JiraSite/address(from:)``:
    /// `https`, or plain `http` only to this Mac, as the Dev build's stand-in
    /// is, so the token never travels in the clear. Throws
    /// ``TrackerAccountError/invalidSiteAddress`` otherwise. A board id that
    /// is not ASCII letters and digits counts as no board.
    public init(
        address: String, signIn: TrelloSignIn, board: String?, transport: any HTTPFetching,
        clock: any Clock<Duration>,
    ) throws(TrackerAccountError) {
        guard let root = JiraSite.address(from: address) else { throw .invalidSiteAddress }
        self.address = root
        self.signIn = signIn
        self.board = board.flatMap { Self.isPlainID($0, length: 1 ... 64) ? $0 : nil }
        self.transport = transport
        self.clock = clock
    }

    /// The page on Trello where the member gives a read-only token that never
    /// expires to `key`, for the app named `appName`, or `nil` when the key is
    /// not well formed. Trello shows the token on the page, since no return
    /// address is given.
    public static func authorizationPage(key: String, appName: String) -> URL? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isPlainID(key, length: 1 ... maximumSignInLength),
              var components = URLComponents(string: "https://trello.com/1/authorize")
        else { return nil }
        components.queryItems = [
            URLQueryItem(name: "expiration", value: "never"),
            URLQueryItem(name: "scope", value: "read"),
            URLQueryItem(name: "response_type", value: "token"),
            URLQueryItem(name: "name", value: appName),
            URLQueryItem(name: "key", value: key),
        ]
        return components.url
    }

    /// Asks Trello who the member is, which fails unless the key and the token fit.
    public func checkSignIn() async throws {
        _ = try await memberName()
    }

    /// The member's full name, or the user name when the full name is blank.
    public func memberName() async throws -> String {
        let member: Member = try await get("1/members/me", ["fields": "fullName,username"])
        let name = [member.fullName, member.username].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let name else { throw IssueTrackerError.unexpectedResponse }
        return name
    }

    /// The member's open boards, by name.
    public func scopes() async throws -> [TrackerScope] {
        let boards: [Lossy<Board>] = try await get("1/members/me/boards", ["filter": "open", "fields": "name"])
        return boards.compactMap(\.value)
            .filter { Self.isPlainID($0.id, length: 1 ... 64) }
            .map { TrackerScope(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The open cards in open lists the member is on, on the board when there is one.
    public func myIssues() async throws -> [Issue] {
        let cards: [Lossy<Card>] = try await get("1/members/me/cards", [
            "filter": "visible", "fields": Self.cardFields,
        ])
        return issues(from: cards.compactMap(\.value), onBoardOnly: true)
    }

    /// The open cards that match `text` as Trello searches, on the board when
    /// there is one, or on the member's boards. Blank text finds none and sends nothing.
    public func search(_ text: String) async throws -> [Issue] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let found: SearchResult = try await get("1/search", [
            "query": text, "modelTypes": "cards", "idBoards": board ?? "mine", "card_fields": Self.cardFields,
            "cards_limit": "50", "partial": "true",
        ])
        return issues(from: (found.cards ?? []).compactMap(\.value), onBoardOnly: true)
    }

    /// The card `reference` names: `#44` or `44` on the board, a short link
    /// such as `AbCd1234`, or a card's address on trello.com. Anything else,
    /// or a number without a board, finds none and sends nothing.
    public func issue(for reference: String) async throws -> Issue? {
        switch TrelloReference(reference) {
        case let .number(number):
            guard let board else { return nil }
            let cards: [Lossy<Card>]? = try await fetch(
                "1/boards/\(board)/cards", ["fields": Self.cardFields], missingIsNil: true,
            )
            let issues = issues(from: (cards ?? []).compactMap(\.value), onBoardOnly: false)
            return issues.first { $0.key == "#\(number)" }
        case let .shortLink(shortLink):
            // Eight ASCII letters and digits, see ``TrelloReference``, so one path segment.
            let card: Card? = try await fetch("1/cards/\(shortLink)", ["fields": Self.cardFields], missingIsNil: true)
            return card.flatMap(\.issue)
        case nil:
            return nil
        }
    }

    /// Whether ``issue(for:)`` asks Trello about `reference`: a short link or
    /// a card's address, or a number on a project with a board. A number
    /// without a board, or anything else, it cannot tell.
    public func canLookUp(_ reference: String) -> Bool {
        switch TrelloReference(reference) {
        case .number: board != nil
        case .shortLink: true
        case nil: false
        }
    }

    /// Whether `value` is only ASCII letters and digits, with a length in `length`.
    static func isPlainID(_ value: String, length: ClosedRange<Int>) -> Bool {
        length.contains(value.utf8.count) && value.utf8.allSatisfy {
            (0x30 ... 0x39).contains($0) || (0x41 ... 0x5A).contains($0) || (0x61 ... 0x7A).contains($0)
        }
    }

    // MARK: - Requests

    /// The open cards among `cards` as issues, only those on the board when
    /// `onBoardOnly` and there is one.
    private func issues(from cards: [Card], onBoardOnly: Bool) -> [Issue] {
        cards
            .filter { $0.closed != true && (!onBoardOnly || board == nil || $0.idBoard == board) }
            .compactMap(\.issue)
    }

    /// The answer to a GET of `path` with `query`, decoded.
    private func get<Value: Decodable>(_ path: String, _ query: [String: String]) async throws -> Value {
        guard let value: Value = try await fetch(path, query, missingIsNil: false) else {
            throw IssueTrackerError.unexpectedResponse
        }
        return value
    }

    /// The answer to a GET of `path` with `query`, decoded, or the error its
    /// status means. With `missingIsNil`, a card or board Trello does not
    /// know, which it answers with 400 or 404, is `nil`.
    private func fetch<Value: Decodable>(
        _ path: String, _ query: [String: String], missingIsNil: Bool,
    ) async throws -> Value? {
        let request = try request(path, query)
        var tries = 0
        while true {
            let (data, response) = try await send(request)
            switch response.statusCode {
            case 200 ..< 300:
                do {
                    return try JSONDecoder().decode(Value.self, from: data)
                } catch {
                    throw IssueTrackerError.unexpectedResponse
                }
            case 400 where missingIsNil, 404 where missingIsNil:
                return nil
            case 401:
                throw IssueTrackerError.signInRefused
            case 429:
                let retryAfter = response.value(forHTTPHeaderField: "Retry-After")
                guard let delay = JiraTracker.retryDelay(afterTry: tries, retryAfter: retryAfter) else {
                    throw IssueTrackerError.busy
                }
                try await clock.sleep(for: delay)
                tries += 1
            default:
                throw IssueTrackerError.unexpectedResponse
            }
        }
    }

    private func request(_ path: String, _ query: [String: String]) throws -> URLRequest {
        var components = URLComponents(url: address.appending(path: path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus sign in a search would otherwise reach Trello as a space.
        let encodedQuery = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encodedQuery
        guard let url = components?.url else { throw IssueTrackerError.unexpectedResponse }
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        // In a header, so neither the key nor the token is ever part of an address.
        request.setValue(
            "OAuth oauth_consumer_key=\"\(signIn.key)\", oauth_token=\"\(signIn.token)\"",
            forHTTPHeaderField: "Authorization",
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await transport.fetch(request, upTo: Self.responseLimit)
            guard data.count <= Self.responseLimit else { throw IssueTrackerError.unexpectedResponse }
            return (data, response)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw IssueTrackerError.unreachable
        }
    }
}

/// What a reference to one Trello card names, read without the network.
enum TrelloReference: Equatable {
    /// A card's number on its board, from `#44` or `44`.
    case number(Int)
    /// A card's 8-character short link, alone or from its address.
    case shortLink(String)

    /// The longest reference that is read at all.
    static let maximumLength = 2048

    /// What `reference` names, without the whitespace around it, or `nil`
    /// when it names no card: too long, a number of more than seven digits,
    /// or an address that is not a card's on trello.com.
    init?(_ reference: String) {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard reference.utf8.count <= Self.maximumLength else { return nil }
        if let number = Self.number(in: reference) {
            self = .number(number)
        } else if let shortLink = Self.shortLink(in: reference) {
            self = .shortLink(shortLink)
        } else {
            return nil
        }
    }

    /// The number `#44` or `44` names, of one to seven ASCII digits.
    private static func number(in reference: String) -> Int? {
        let digits = reference.hasPrefix("#") ? reference.dropFirst() : Substring(reference)
        guard (1 ... 7).contains(digits.utf8.count), digits.utf8.allSatisfy({ (0x30 ... 0x39).contains($0) })
        else { return nil }
        return Int(digits)
    }

    /// The short link alone, or the one in a card's address on trello.com.
    private static func shortLink(in reference: String) -> String? {
        if TrelloTracker.isPlainID(reference, length: 8 ... 8) {
            return reference
        }
        guard let url = URL(string: reference), url.scheme?.lowercased() == "https",
              url.host()?.lowercased() == "trello.com", url.user() == nil, url.port == nil
        else { return nil }
        let parts = url.pathComponents
        guard parts.count >= 3, parts[1] == "c", TrelloTracker.isPlainID(parts[2], length: 8 ... 8) else { return nil }
        return parts[2]
    }
}

// The fields of Trello's answers that the app reads. Every other field is left out.

/// One item of a list, or `nil` when its shape is wrong, so one bad item
/// drops itself and not the whole list.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) {
        // A wrong shape is what `nil` means here, so the error itself is not needed.
        value = try? Value(from: decoder)
    }
}

/// A Trello card, with the fields ``TrelloTracker/cardFields`` asks for.
private struct Card: Decodable {
    let idShort: Int
    let name: String
    let shortLink: String
    let idBoard: String?
    let closed: Bool?

    /// The card as an issue: `#44`, its name, and its address on trello.com,
    /// or `nil` when its short link is not one.
    var issue: Issue? {
        guard TrelloTracker.isPlainID(shortLink, length: 8 ... 8) else { return nil }
        return Issue(
            trackerKind: .trello, key: "#\(idShort)", title: name,
            webAddress: URL(string: "https://trello.com/c/\(shortLink)"),
        )
    }
}

/// What a search finds: only cards are asked for.
private struct SearchResult: Decodable {
    let cards: [Lossy<Card>]?
}

/// A Trello board, with its id and name.
private struct Board: Decodable {
    let id: String
    let name: String
}

/// The member, with the fields the account's name comes from.
private struct Member: Decodable {
    let fullName: String?
    let username: String?
}
