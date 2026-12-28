import Darwin
import DontBurnCore
import Foundation
import Synchronization
import Testing

/// Card #139: the hook socket answers a request from the hook tool's `run`
/// and `status` to the sender that bound a path, and each build's socket is
/// its own. Card #259: only events that hold reach the main actor, and no
/// more than so many in a second. Real sockets for two made-up builds, in a
/// temporary folder.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HookSocketRequestTests {
    private let folder: String
    private let release: HookSocket
    private let dev: HookSocket
    private let releaseAddress: UnixSocketAddress
    private let devAddress: UnixSocketAddress
    /// The time messages come at, for both sockets.
    private let clock = CountedClock()
    /// What reached either socket, in the order it was handed on.
    private let arrivals = AsyncStream<String>.makeStream()

    init() throws {
        var template = Array("/tmp/dontburn-test.XXXXXX".utf8CString)
        folder = try #require(mkdtemp(&template).map { String(cString: $0) })
        let support = URL(filePath: folder, directoryHint: .isDirectory)
        let releaseURL = HookChannel.url(bundleIdentifier: "com.example.dontburn", applicationSupport: support)
        let devURL = HookChannel.url(bundleIdentifier: "com.example.dontburn.dev", applicationSupport: support)
        releaseAddress = try UnixSocketAddress(path: releaseURL.path(percentEncoded: false))
        devAddress = try UnixSocketAddress(path: devURL.path(percentEncoded: false))
        release = HookSocket(url: releaseURL, now: clock.now)
        dev = HookSocket(url: devURL, now: clock.now)
        for (name, socket) in [("release", release), ("dev", dev)] {
            let arrivals = arrivals.continuation
            socket.onRequest = { message in
                let request = (try? OutsideRequest(message: message)).map { "\($0)" } ?? "unreadable"
                arrivals.yield("\(name) request \(request)")
                return OutsideAnswer(text: "\(name) took it").message
            }
            try socket.start { event, _ in
                arrivals.yield("\(name) event \(event.name) \(event.sessionID)")
            }
        }
    }

    /// Closes both sockets and removes the folder, which holds only what the test made.
    private func close() {
        release.stop()
        dev.stop()
        for name in ["com.example.dontburn", "com.example.dontburn.dev"] {
            rmdir(folder + "/" + name)
        }
        rmdir(folder)
    }

    /// A socket bound to a path in the folder, as the tool's `run` and `status` bind one.
    private func boundClient() throws -> (socket: Int32, path: String) {
        let path = folder + "/answer"
        let client = socket(AF_UNIX, SOCK_DGRAM, 0)
        #expect(try UnixSocketAddress(path: path).withSocketAddress { bind(client, $0, $1) } == 0)
        return (client, path)
    }

    private func send(_ message: Data, from client: Int32, to address: UnixSocketAddress) {
        let sent = message.withUnsafeBytes { bytes in
            address.withSocketAddress { sendto(client, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, $1) }
        }
        #expect(sent == message.count)
    }

    /// A `Stop` of the made-up session `id`, as the hook tool sends it.
    private func stopEvent(of id: String) -> Data {
        Data(#"{"hook_event_name":"Stop","session_id":"\#(id)"}"#.utf8)
    }

    /// The answer waiting for `client`, or `nil` when none came.
    private func answer(for client: Int32) -> OutsideAnswer? {
        var buffer = [UInt8](repeating: 0, count: OutsideAnswer.maximumSize + 1)
        let count = recv(client, &buffer, buffer.count, MSG_DONTWAIT)
        return count < 0 ? nil : OutsideAnswer(message: Data(buffer[..<count]))
    }

    @Test func `a request reaches only the build it names, and the sender gets that build's answer`() async throws {
        defer { close() }
        let (client, path) = try boundClient()
        let unbound = socket(AF_UNIX, SOCK_DGRAM, 0)
        defer {
            Darwin.close(client)
            Darwin.close(unbound)
            unlink(path)
        }
        var next = arrivals.stream.makeAsyncIterator()

        send(OutsideRequest.run("acme 2h").message, from: client, to: devAddress)
        #expect(await next.next() == "dev request run(\"acme 2h\")")
        // The answer went out before the test went on.
        #expect(answer(for: client) == OutsideAnswer(text: "dev took it"))
        // A marker after it: had the request reached Release too, Release would have handed it on first.
        send(stopEvent(of: "marker"), from: unbound, to: releaseAddress)
        #expect(await next.next() == "release event Stop marker")

        send(OutsideRequest.status.message, from: client, to: releaseAddress)
        #expect(await next.next() == "release request status")
        #expect(answer(for: client) == OutsideAnswer(text: "release took it"))
        send(stopEvent(of: "marker"), from: unbound, to: devAddress)
        #expect(await next.next() == "dev event Stop marker")
        // Each request was answered once.
        #expect(answer(for: client) == nil)
    }

    @Test func `an event from a sender that bound no path goes to the sessions, and what is no event nowhere`() async {
        defer { close() }
        let unbound = socket(AF_UNIX, SOCK_DGRAM, 0)
        defer { Darwin.close(unbound) }
        var next = arrivals.stream.makeAsyncIterator()

        // Even a request is only an event without a path to answer, and it is none that holds.
        send(OutsideRequest.status.message, from: unbound, to: devAddress)
        send(Data(#"{"hook_event_name":"Stop"}"#.utf8), from: unbound, to: devAddress)
        send(Data("not json".utf8), from: unbound, to: devAddress)
        send(stopEvent(of: "acme"), from: unbound, to: devAddress)
        // Had one of the three before it been handed on, it would have come first.
        #expect(await next.next() == "dev event Stop acme")
    }

    @Test func `a flood brings no more events than a second takes, and a later one still comes`() async {
        defer { close() }
        let unbound = socket(AF_UNIX, SOCK_DGRAM, 0)
        defer { Darwin.close(unbound) }
        let flood = stopEvent(of: "flood")
        let count = 2 * HookSocket.mostPerSecond
        clock.moveOn(after: count)

        var sent = 0
        while sent < count {
            // One the socket has no room for goes again once it read some.
            let size = flood.withUnsafeBytes { bytes in
                devAddress.withSocketAddress { sendto(unbound, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, $1) }
            }
            if size == flood.count {
                sent += 1
            } else {
                await Task.yield()
            }
        }
        while !clock.hasMovedOn {
            await Task.yield()
        }
        send(stopEvent(of: "later"), from: unbound, to: devAddress)
        var next = arrivals.stream.makeAsyncIterator()
        var flooded = 0
        while let arrival = await next.next(), arrival != "dev event Stop later" {
            flooded += 1
        }
        #expect(flooded == HookSocket.mostPerSecond)
    }
}

/// A clock that stands still, and is a second later once it was read so many
/// times. A socket reads it once for each message.
private final class CountedClock: Sendable {
    private let readsLeft = Mutex(Int.max)

    /// Moves on by a second after `count` more reads.
    func moveOn(after count: Int) {
        readsLeft.withLock { $0 = count }
    }

    /// Whether the next message comes a second later.
    var hasMovedOn: Bool {
        readsLeft.withLock { $0 == 0 }
    }

    var now: @Sendable () -> Date {
        { [self] in
            readsLeft.withLock { left in
                guard left > 0 else { return Date(timeIntervalSince1970: 1) }
                left -= 1
                return Date(timeIntervalSince1970: 0)
            }
        }
    }
}
