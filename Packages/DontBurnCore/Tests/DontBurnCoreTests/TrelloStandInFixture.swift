@testable import DontBurnCore
import Foundation
import Synchronization

let trelloResponses = URL(filePath: #filePath)
    .deletingLastPathComponent() // DontBurnCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // DontBurnCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()
    .appending(path: "scripts/trello-stand-in/responses")

let acmeWebBoard = "60a000000000000000000001"
let globexCMSBoard = "60a000000000000000000002"

let sampleTrelloSignIn = TrelloSignIn(key: "acmesamplekey", token: "acmesampletoken")

/// Trello's API with no network: by default it answers each request with the
/// stand-in's file for its path, as `scripts/trello-stand-in/serve` does, and
/// 404 when there is none. It keeps every request and the limit it was read up to.
final class TrelloStandInTransport: HTTPFetching {
    private let sent = Mutex<[(request: URLRequest, limit: Int)]>([])
    private let answer: @Sendable (URLRequest) throws -> (Data, Int)

    init(answer: @escaping @Sendable (URLRequest) throws -> (Data, Int) = TrelloStandInTransport.standIn) {
        self.answer = answer
    }

    convenience init(body: String, status: Int = 200) {
        self.init { _ in (Data(body.utf8), status) }
    }

    var requests: [URLRequest] {
        sent.withLock { $0.map(\.request) }
    }

    var limits: [Int] {
        sent.withLock { $0.map(\.limit) }
    }

    var paths: [String] {
        requests.map { $0.url?.path() ?? "" }
    }

    func fetch(_ request: URLRequest, upTo limit: Int) async throws -> (Data, HTTPURLResponse) {
        sent.withLock { $0.append((request, limit)) }
        let (data, status) = try answer(request)
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])
        else { throw URLError(.badServerResponse) }
        return (data, response)
    }

    func tracker(
        board: String? = nil, address: String = TrelloTracker.defaultAddress, clock: SkippingClock = SkippingClock(),
    ) throws -> TrelloTracker {
        try TrelloTracker(address: address, signIn: sampleTrelloSignIn, board: board, transport: self, clock: clock)
    }

    static func standIn(_ request: URLRequest) -> (Data, Int) {
        let path = String((request.url?.path() ?? "").dropFirst())
        // No file is a path the stand-in does not know, which it answers with 404.
        guard let data = try? Data(contentsOf: trelloResponses.appending(path: path + ".json")) else {
            return (Data(), 404)
        }
        return (data, 200)
    }
}

extension URLRequest {
    var query: [String: String] {
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
    }
}
