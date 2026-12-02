@testable import DontBurnCore
import Foundation
import Synchronization

/// The Trello stand-in's answers, which the Dev build is checked against too,
/// so the tests and the stand-in agree.
let trelloResponses = URL(filePath: #filePath)
    .deletingLastPathComponent() // DontBurnCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // DontBurnCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()
    .appending(path: "scripts/trello-stand-in/responses")

/// The stand-in's Acme web board, with the cards #44, #45 and #46.
let acmeWebBoard = "60a000000000000000000001"
/// The stand-in's Globex CMS board, with the card #7.
let globexCMSBoard = "60a000000000000000000002"

/// Made-up credentials. Neither is ever a real key or token.
let sampleCredentials = TrelloCredentials(key: "acmesamplekey", token: "acmesampletoken")!

/// A transport that answers as the stand-in does, or as `answer` says, and
/// keeps every request it was sent. No request leaves the test.
final class TrelloStandInTransport: Sendable {
    private let sent = Mutex<[URLRequest]>([])
    private let answer: @Sendable (URLRequest) throws -> (Data, Int)

    /// Answers with `answer`, or with the stand-in's file for the request's path.
    init(answer: @escaping @Sendable (URLRequest) throws -> (Data, Int) = TrelloStandInTransport.standIn) {
        self.answer = answer
    }

    /// Answers every request with `body` and `status`.
    convenience init(body: String, status: Int = 200) {
        self.init { _ in (Data(body.utf8), status) }
    }

    /// The requests sent so far, in order.
    var requests: [URLRequest] {
        sent.withLock { $0 }
    }

    /// The paths of the requests sent so far.
    var paths: [String] {
        requests.map { $0.url?.path() ?? "" }
    }

    var transport: TrackerTransport {
        { request in
            self.sent.withLock { $0.append(request) }
            return try self.answer(request)
        }
    }

    /// Trello at its own address, through this transport, on `board`.
    func tracker(board: String? = nil) throws -> TrelloTracker {
        try TrelloTracker(
            address: TrelloTracker.defaultAddress, credentials: sampleCredentials, board: board, transport: transport,
        )
    }

    /// The stand-in's answer: `responses/<path>.json` with 200, or 404 when
    /// there is no such file, as Python's file server answers.
    static func standIn(_ request: URLRequest) -> (Data, Int) {
        let path = String((request.url?.path() ?? "").dropFirst())
        // A file the stand-in lacks is its 404, so the error itself is not needed.
        guard let data = try? Data(contentsOf: trelloResponses.appending(path: path + ".json")) else {
            return (Data(), 404)
        }
        return (data, 200)
    }
}

extension URLRequest {
    /// The request's query, by name.
    var query: [String: String] {
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
    }
}
