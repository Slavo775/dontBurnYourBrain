import Darwin
import DontBurnCore
import Foundation
import os
import Synchronization

/// The app's end of the hook channel: receives the hook tool's messages.
@MainActor
protocol HookMessageReceiving: AnyObject {
    /// Starts receiving, and hands each event that ``HookEvent/decode(_:)``
    /// takes to `receive` on the main actor, in the order they came, with the
    /// time each came. A message it refuses goes no further than the log.
    ///
    /// Throws when the channel cannot be opened.
    func start(receiving receive: @escaping @MainActor (HookEvent, Date) -> Void) throws

    /// Stops receiving and removes the channel.
    func stop()
}

/// Why the hook socket could not be opened. Names no path, so it can go to the log.
enum HookSocketError: Error {
    /// Another running copy of this build listens on the socket.
    case inUse
    /// Something other than a socket sits at the socket's path.
    case notASocket
    /// The socket's folder could not be made.
    case folderUnavailable
    /// A system call failed with an `errno` code.
    case system(call: String, code: Int32)
}

/// The hook channel as a Unix datagram socket that only this user can send to.
///
/// One datagram is one message, so nothing is framed and no sender is waited
/// for: the hook tool sends without blocking and is gone. A message larger
/// than ``HookEvent/maximumSize`` arrives cut to one byte more, which
/// ``HookEvent/decode(_:)`` then refuses.
///
/// Any program of this user can send to it, so the messages are read and
/// checked on a queue of the socket's own, and only events that hold reach
/// the main actor. Above ``mostPerSecond`` they are dropped unread, and the
/// log says once a second how many.
///
/// Only the tool's `run` and `status` commands send from an address of their
/// own, in a folder only this user can open, and wait there for one datagram
/// back. Their requests go to ``onRequest`` instead of the receiver, and its
/// answer goes back to that address, at most ``OutsideAnswer/maximumSize``.
///
/// Sending to a socket needs write permission on its file, so mode 0600 keeps
/// other users of the Mac out. For the moment between `bind` and `chmod`,
/// `~/Library` itself is open to its owner only.
@MainActor
final class HookSocket: HookMessageReceiving {
    /// Room for a burst of events while the main actor is busy: hundreds of
    /// typical ones, or 16 of the largest.
    private static let receiveBufferSize = Int32(16 * HookEvent.maximumSize)
    /// How many messages of either kind are taken in a second. Ten busy
    /// sessions send a few dozen.
    nonisolated static let mostPerSecond = 200
    /// How many messages the queue reads in one go. What is left calls it
    /// again, so a flood never keeps the log and the closing waiting.
    private nonisolated static let mostPerRead = 256
    private nonisolated static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions",
    )

    /// Answers a request of the hook tool's `run` or `status` command, with
    /// the answer to send back. Without it a request gets no answer.
    var onRequest: ((Data) -> Data)?

    private let path: String
    /// The time a message comes at.
    private let now: @Sendable () -> Date
    private var source: (any DispatchSourceRead)?
    /// The open socket, which the source closes once it is cancelled.
    private var socket: Int32 = -1

    /// The socket at `url`, which ``start(receiving:)`` opens, whose messages come at the time `now` gives.
    init(url: URL, now: @escaping @Sendable () -> Date = { .now }) {
        self.now = now
        path = url.path(percentEncoded: false)
    }

    func start(receiving receive: @escaping @MainActor (HookEvent, Date) -> Void) throws {
        guard source == nil else { return }
        let address = try UnixSocketAddress(path: path)
        do {
            let folder = URL(filePath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            // The error's description holds the path.
            throw HookSocketError.folderUnavailable
        }
        try removeLeftover(at: address)
        let socket = try check("socket", Darwin.socket(AF_UNIX, SOCK_DGRAM, 0))
        do {
            try check("bind", address.withSocketAddress { bind(socket, $0, $1) })
        } catch {
            close(socket)
            throw error
        }
        do {
            try check("chmod", chmod(path, 0o600))
            var bufferSize = Self.receiveBufferSize
            let size = socklen_t(MemoryLayout<Int32>.size)
            try check("setsockopt", setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &bufferSize, size))
            // A datagram may not be larger than the send buffer, 2048 bytes by default.
            var answerSize = Int32(OutsideAnswer.maximumSize)
            try check("setsockopt", setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &answerSize, size))
            try check("fcntl", fcntl(socket, F_SETFL, O_NONBLOCK))
        } catch {
            close(socket)
            unlink(path)
            throw error
        }
        let source = Self.readSource(of: socket, at: now, receive: receive) { [weak self] message, sender in
            self?.answer(message, to: sender)
        }
        source.resume()
        self.source = source
        self.socket = socket
    }

    /// Sends ``onRequest``'s answer to `message` back to `sender`, without
    /// waiting. It is lost when the sender is gone.
    private func answer(_ message: Data, to sender: UnixSocketAddress) {
        // Once the source is cancelled the socket may be closed, and its number another file's.
        guard source != nil, let answer = onRequest?(message) else { return }
        _ = answer.withUnsafeBytes { bytes in
            sender.withSocketAddress { sendto(socket, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, $1) }
        }
    }

    func stop() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        // ponytail: removes whatever socket is at the path now. Only a socket
        // file deleted by hand while the app ran lets another copy put its
        // own there. Compare the inode from bind if that ever matters.
        unlink(path)
    }

    /// Removes a socket a copy of this build that crashed left behind. A
    /// socket another running copy listens on, and anything that is not a
    /// socket, are left alone, and opening fails.
    ///
    /// ponytail: two copies starting in the same instant can both find no
    /// listener, and the second's `bind` then fails with `EADDRINUSE`.
    private func removeLeftover(at address: UnixSocketAddress) throws {
        var status = stat()
        guard lstat(path, &status) == 0 else { return }
        guard status.st_mode & S_IFMT == S_IFSOCK else { throw HookSocketError.notASocket }
        let probe = try check("socket", Darwin.socket(AF_UNIX, SOCK_DGRAM, 0))
        defer { close(probe) }
        guard address.withSocketAddress({ connect(probe, $0, $1) }) != 0 else { throw HookSocketError.inUse }
        guard errno == ECONNREFUSED else { throw HookSocketError.system(call: "connect", code: errno) }
        try check("unlink", unlink(path))
    }

    /// `result` of the system call named `call`, or its `errno` as an error when it failed.
    @discardableResult
    private func check(_ call: String, _ result: Int32) throws -> Int32 {
        guard result != -1 else { throw HookSocketError.system(call: call, code: errno) }
        return result
    }

    /// A source that reads `socket` on a queue of its own, off the main
    /// thread, and hands each message from an address to `request`, and the
    /// event in every other to `receive`.
    ///
    /// `nonisolated`, so its handlers are not taken as the main actor's and
    /// run on that queue.
    private nonisolated static func readSource(
        of socket: Int32,
        at now: @escaping @Sendable () -> Date,
        receive: @escaping @MainActor (HookEvent, Date) -> Void,
        request: @escaping @MainActor (Data, UnixSocketAddress) -> Void,
    ) -> any DispatchSourceRead {
        let queue = DispatchQueue(label: "hook-socket")
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        let limit = Mutex(RateLimit(mostPerSecond: mostPerSecond))
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: HookEvent.maximumSize + 1)
            for _ in 0 ..< mostPerRead {
                // A sender that bound no path leaves both as they are.
                var sender = sockaddr_un()
                var length = socklen_t(MemoryLayout<sockaddr_un>.size)
                let count = withUnsafeMutablePointer(to: &sender) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(socket, &buffer, buffer.count, 0, $0, &length)
                    }
                }
                // Until the socket is empty, which a non-blocking recvfrom reports as EAGAIN.
                guard count >= 0 else { return }
                let arrival = now()
                let (passes, dropped) = limit.withLock { ($0.take(at: arrival), $0.dropped) }
                guard passes else {
                    // The first one waits a second for the rest, so a flood writes one line a second.
                    if dropped == 1 {
                        queue.asyncAfter(deadline: .now() + 1) {
                            log.error("Dropped \(limit.withLock { $0.takeDropped() }) hook messages of a flood")
                        }
                    }
                    continue
                }
                let message = Data(buffer[..<count])
                // The main queue keeps the order the messages came in.
                if let address = UnixSocketAddress(sender: sender, length: length) {
                    DispatchQueue.main.async { request(message, address) }
                } else if let event = event(in: message) {
                    DispatchQueue.main.async { receive(event, arrival) }
                }
            }
        }
        source.setCancelHandler { close(socket) }
        return source
    }

    /// The event in `message`, or `nil`, with the reason in the log, when it is refused.
    private nonisolated static func event(in message: Data) -> HookEvent? {
        do {
            return try HookEvent.decode(message)
        } catch {
            log.error("Refused a hook message: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
