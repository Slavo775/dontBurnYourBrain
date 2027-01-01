import Foundation
import Synchronization

/// Cuts what a program prints into lines, and hands them out one by one.
///
/// What comes from a program comes from outside the app, so no more than a
/// set size is kept: a longer line ends the inbox. Once it ended, for that or
/// because the program did or took too long, every wait gets the reason.
public final class LineInbox: Sendable {
    private struct State {
        /// The start of a line whose break did not come yet.
        var partial = Data()
        /// The lines nobody asked for yet, oldest first.
        var lines: [Data] = []
        /// Whether nothing more is printed.
        var isClosed = false
        /// Why the program ended.
        var last: (any Error)?
        var end: (any Error)?
        var waiting: CheckedContinuation<Data, any Error>?

        var size: Int {
            lines.reduce(partial.count) { $0 + $1.count }
        }

        /// What the one who waits gets now, or `nil` while there is nothing for him.
        mutating func delivery() -> Delivery? {
            if isClosed, let last {
                end = end ?? last
            }
            guard let waiting else { return nil }
            let result: Result<Data, any Error>
            if !lines.isEmpty {
                result = .success(lines.removeFirst())
            } else if let end {
                result = .failure(end)
            } else {
                return nil
            }
            self.waiting = nil
            return Delivery(waiting: waiting, result: result)
        }
    }

    /// A wait and its result, to resume outside the lock.
    private struct Delivery {
        let waiting: CheckedContinuation<Data, any Error>
        let result: Result<Data, any Error>

        func resume() {
            waiting.resume(with: result)
        }
    }

    private let limit: Int
    private let state = Mutex(State())

    /// An empty inbox that keeps at most `limit` bytes.
    public init(limit: Int) {
        self.limit = limit
    }

    /// Takes `chunk`, the next part of what the program printed. More than the
    /// limit ends the inbox with ``IssueTrackerError/noAnswer``, since what the
    /// program did before is unknown.
    public func take(_ chunk: Data) {
        let delivery = state.withLock { state -> Delivery? in
            guard state.end == nil else { return nil }
            var rest = chunk[...]
            while let lineBreak = rest.firstIndex(of: 0x0A) {
                state.lines.append(state.partial + rest[..<lineBreak])
                state.partial = Data()
                rest = rest[rest.index(after: lineBreak)...]
            }
            state.partial += rest
            if state.size > limit {
                state.partial = Data()
                state.lines = []
                state.end = IssueTrackerError.noAnswer
            }
            return state.delivery()
        }
        delivery?.resume()
    }

    /// Takes that nothing more is printed.
    public func close() {
        let delivery = state.withLock { state -> Delivery? in
            state.isClosed = true
            return state.delivery()
        }
        delivery?.resume()
    }

    /// Takes that the program ended because of `reason`, which ends the inbox
    /// once it is closed too. The system tells the two in any order, and the
    /// last line may be read only after the program is gone.
    public func finish(because reason: any Error) {
        let delivery = state.withLock { state -> Delivery? in
            state.last = state.last ?? reason
            return state.delivery()
        }
        delivery?.resume()
    }

    /// Ends the inbox now because of `reason`. The lines that came before
    /// stay. One that ended already keeps its first reason.
    public func end(because reason: any Error) {
        let delivery = state.withLock { state -> Delivery? in
            state.end = state.end ?? reason
            return state.delivery()
        }
        delivery?.resume()
    }

    /// The next line, without its line break, once it is there. Throws why
    /// the inbox ended. Only one can wait at a time: another gets
    /// ``IssueTrackerError/busy``.
    public func next() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let delivery = state.withLock { state -> Delivery? in
                guard state.waiting == nil else {
                    return Delivery(waiting: continuation, result: .failure(IssueTrackerError.busy))
                }
                state.waiting = continuation
                return state.delivery()
            }
            delivery?.resume()
        }
    }
}
