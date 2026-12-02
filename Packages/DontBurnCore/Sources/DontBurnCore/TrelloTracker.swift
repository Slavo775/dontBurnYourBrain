import Foundation

/// Sends one request to an issue tracker and returns the body of its answer
/// and the HTTP status code. Injected, so tests never touch the network.
public typealias TrackerTransport = @Sendable (URLRequest) async throws -> (Data, Int)

/// The transport the app uses: an ephemeral session, which keeps no cache and
/// no cookies on disk, and follows no redirect, so the key and the token are
/// never sent on to another address.
public let urlSessionTransport: TrackerTransport = { request in
    let (data, response) = try await trackerSession.data(for: request, delegate: NoRedirects())
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
}

private let trackerSession = URLSession(configuration: .ephemeral)

/// Refuses every redirect, so a request ends with the redirect's own answer.
private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest,
    ) async -> URLRequest? {
        nil
    }
}

/// A Trello API key and a user's token for it, as the app keeps them.
public struct TrelloCredentials: Hashable, Sendable {
    /// The API key of the Power-Up the user registered.
    public let key: String
    /// The token the user gave that key.
    public let token: String

    /// The longest key or token that is accepted. Trello's are about 32 and 76 characters.
    static let maximumLength = 256

    /// `key` and `token` without the whitespace around them, or `nil` unless
    /// each holds only ASCII letters and digits, up to 256 of them, so neither
    /// can break the header it is sent in.
    public init?(key: String, token: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TrelloTracker.isPlainID(key, length: 1 ... Self.maximumLength),
              TrelloTracker.isPlainID(token, length: 1 ... Self.maximumLength)
        else { return nil }
        self.key = key
        self.token = token
    }

    /// The credentials kept as `secret`, as ``secret`` writes them, or `nil`
    /// when it is not in that form.
    public init?(secret: String) {
        let parts = secret.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        self.init(key: String(parts[0]), token: String(parts[1]))
    }

    /// The key and the token as one secret, for one Keychain item.
    public var secret: String {
        "\(key):\(token)"
    }

    /// The page on Trello where the user gives a read-only token that never
    /// expires to `key`, for the app named `appName`, or `nil` when the key is
    /// not well formed. Trello shows the token on the page, since no return
    /// address is given.
    public static func authorizationPage(key: String, appName: String) -> URL? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TrelloTracker.isPlainID(key, length: 1 ... maximumLength),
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
}

/// Trello, reached through its REST API with a key and a read-only token.
///
/// It lists the open cards in open lists that the user is a member of,
/// searches cards, and looks one up by its number on the board, its short
/// link or its address. It keeps no time. With a board, listing, search and
/// lookup by number stay on that board. Without one, listing and search span
/// the user's boards, and a number alone finds nothing.
public struct TrelloTracker: IssueTracking {
    /// Trello's API address.
    public static let defaultAddress = "https://api.trello.com"
    /// The largest answer that is decoded at all.
    static let maximumResponseSize = 4 << 20
    /// How long one request may take.
    static let timeout: TimeInterval = 15
    /// The card fields every request asks for.
    static let cardFields = "idShort,name,shortLink,idBoard,closed"

    /// Trello lists, searches and looks up, and links time, but keeps none.
    public let capabilities: Set<TrackerCapability> = [.listMyIssues, .search, .lookUp, .linkTime]

    private let address: URL
    private let credentials: TrelloCredentials
    private let board: String?
    private let transport: TrackerTransport

    /// Trello at `address`, reached with `credentials`, on `board` or on none
    /// when it is `nil`, through `transport`.
    ///
    /// Throws ``IssueTrackerError/unavailable`` unless `address` is `https`,
    /// or plain `http` to this Mac, as the Dev build's stand-in is, so the
    /// token never travels in the clear. A board id that is not ASCII letters
    /// and digits counts as no board.
    public init(
        address: String, credentials: TrelloCredentials, board: String? = nil,
        transport: @escaping TrackerTransport = urlSessionTransport,
    ) throws {
        guard let url = URL(string: address),
              url.scheme == "https" || (url.scheme == "http" && TrelloStandIn.loopbackHosts.contains(url.host() ?? ""))
        else { throw IssueTrackerError.unavailable }
        self.address = url
        self.credentials = credentials
        self.board = board.flatMap { Self.isPlainID($0, length: 1 ... 64) ? $0 : nil }
        self.transport = transport
    }

    /// The open cards in open lists the user is a member of, on the board when there is one.
    public func myIssues() async throws -> [Issue] {
        let cards: [Lossy<Card>] = try await get("1/members/me/cards", [
            "filter": "visible", "fields": Self.cardFields,
        ])
        return issues(from: cards.compactMap(\.value), onBoardOnly: true)
    }

    /// The open cards that match `text` as Trello searches, on the board when
    /// there is one, or on the user's boards. Blank text finds none and sends nothing.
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
            let card: Card? = try await fetch("1/cards/\(shortLink)", ["fields": Self.cardFields], missingIsNil: true)
            return card.flatMap(\.issue)
        case nil:
            return nil
        }
    }

    /// The user's open boards, by name.
    public func places() async throws -> [TrackerPlace] {
        let boards: [Lossy<Board>] = try await get("1/members/me/boards", ["filter": "open", "fields": "name"])
        return boards.compactMap(\.value)
            .filter { Self.isPlainID($0.id, length: 1 ... 64) }
            .map { TrackerPlace(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The user's full name, or the user name when the full name is blank.
    public func accountName() async throws -> String {
        let member: Member = try await get("1/members/me", ["fields": "fullName,username"])
        let name = [member.fullName, member.username].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let name else { throw IssueTrackerError.unexpectedResponse }
        return name
    }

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

    /// The answer to a GET of `path` with `query`, decoded. With
    /// `missingIsNil`, a card or board Trello does not know, which it answers
    /// with 400 or 404, is `nil`.
    @concurrent
    private func fetch<Value: Decodable>(
        _ path: String, _ query: [String: String], missingIsNil: Bool,
    ) async throws -> Value? {
        var components = URLComponents(url: address.appending(path: path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus sign in a search would otherwise reach Trello as a space.
        let encodedQuery = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encodedQuery
        guard let url = components?.url else { throw IssueTrackerError.unexpectedResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
        // In a header, so neither the key nor the token is ever part of an address.
        request.setValue(
            "OAuth oauth_consumer_key=\"\(credentials.key)\", oauth_token=\"\(credentials.token)\"",
            forHTTPHeaderField: "Authorization",
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let status: Int
        do {
            (data, status) = try await transport(request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            throw IssueTrackerError.unreachable
        }
        switch status {
        case 200 ... 299: break
        case 400 where missingIsNil, 404 where missingIsNil: return nil
        case 401: throw IssueTrackerError.unauthorized
        case 429: throw IssueTrackerError.rateLimited
        default: throw IssueTrackerError.unexpectedResponse
        }
        guard data.count <= Self.maximumResponseSize else { throw IssueTrackerError.unexpectedResponse }
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw IssueTrackerError.unexpectedResponse
        }
    }

    /// Whether `value` is only ASCII letters and digits, with a length in `length`.
    static func isPlainID(_ value: String, length: ClosedRange<Int>) -> Bool {
        length.contains(value.utf8.count) && value.utf8.allSatisfy {
            (0x30 ... 0x39).contains($0) || (0x41 ... 0x5A).contains($0) || (0x61 ... 0x7A).contains($0)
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

/// The user, with the fields the account's name comes from.
private struct Member: Decodable {
    let fullName: String?
    let username: String?
}
