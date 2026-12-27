import Foundation

/// Which build the hook tool reports to.
///
/// Hooks in real profiles name no target and reach the Release build. A
/// scratch project names `--target dev`, or sets `DONTBURN_TARGET=dev`, to
/// reach the Dev build. See "Release and Dev" in `docs/spikes/claude-hook.md`.
public enum HookTarget: String, Sendable {
    /// The daily copy.
    case release
    /// The development build.
    case dev

    /// The target `arguments` and `environment` name, or `nil` when they do
    /// not name exactly one that exists.
    ///
    /// `arguments` are the tool's arguments without its own path. They are
    /// either none, or exactly `--target dev` or `--target release`, which
    /// wins over `DONTBURN_TARGET`. Without arguments, `DONTBURN_TARGET`
    /// names the target, `dev` or `release`, and when it is unset or empty the
    /// target is ``release``. Anything else gives `nil`, so the tool sends
    /// nothing rather than reach the other build: an unknown name, `--target`
    /// without a name, another spelling such as `--target=dev` or `-t dev`, a
    /// stray or extra argument, or a repeat.
    public init?(arguments: [String], environment: [String: String]) {
        let name: String? = switch arguments.count {
        case 0: environment["DONTBURN_TARGET"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.release.rawValue
        case 2 where arguments[0] == "--target": arguments[1]
        default: nil
        }
        guard let target = name.flatMap(Self.init(rawValue:)) else { return nil }
        self = target
    }

    /// The bundle identifier of the target's build in `info`, the hook tool's
    /// own info dictionary, or `nil` when it holds none.
    ///
    /// `project.yml` writes both identifiers into the tool's Info.plist, as
    /// `DontBurnReleaseBundleIdentifier` and `DontBurnDevBundleIdentifier`,
    /// from the same settings the app takes its own from.
    public func bundleIdentifier(in info: [String: Any]) -> String? {
        let key = switch self {
        case .release: "DontBurnReleaseBundleIdentifier"
        case .dev: "DontBurnDevBundleIdentifier"
        }
        return (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Why the hook tool's `issue` command was refused.
public enum IssueCommandError: Error, Equatable, Sendable {
    /// The arguments are not one of the command's two forms.
    case usage
    /// `--target`, or `DONTBURN_TARGET` without it, names neither `dev` nor `release`.
    case target
    /// The command does not run inside a Claude Code session: `CLAUDE_PID`
    /// is not a number above 0, or `CLAUDE_CODE_SESSION_ID` is not set.
    case noSession
    /// The issue was refused, for the reason given.
    case issue(IssueReportError)
}

/// The hook tool's `issue` command, with which a session's agent says which
/// issue the session works on, or that it works on none.
///
/// Its two forms are `issue --key <key> [--title <title>] [--url <address>]
/// [--target dev|release]` and `issue --clear [--target dev|release]`, each
/// option at most once, in any order. The target is chosen as for events:
/// `--target`, otherwise `DONTBURN_TARGET`, otherwise ``HookTarget/release``.
/// The session is the one Claude Code names in the environment of the
/// agent's Bash tool, `CLAUDE_PID` and `CLAUDE_CODE_SESSION_ID`, which follow
/// a `/clear` and a `/resume`.
public struct IssueCommand: Sendable {
    /// The build the report goes to.
    public let target: HookTarget
    /// The message for the app.
    public let report: HookEvent

    /// The command `arguments`, which follow `issue`, run with `environment`.
    ///
    /// Throws the first ``IssueCommandError`` it finds, in the order usage,
    /// target, session, issue.
    public init(arguments: [String], environment: [String: String]) throws(IssueCommandError) {
        var options: [String: String] = [:]
        var rest = arguments[...]
        while let option = rest.popFirst() {
            switch option {
            case "--clear" where options[option] == nil:
                options[option] = ""
            case "--key", "--title", "--url", "--target":
                guard options[option] == nil, let value = rest.popFirst() else { throw .usage }
                options[option] = value
            default:
                throw .usage
            }
        }
        let isClear = options["--clear"] != nil
        guard isClear != (options["--key"] != nil),
              !isClear || options.keys.allSatisfy({ $0 == "--clear" || $0 == "--target" })
        else { throw .usage }
        let targetArguments = options["--target"].map { ["--target", $0] } ?? []
        guard let target = HookTarget(arguments: targetArguments, environment: environment) else { throw .target }
        guard let processID = environment["CLAUDE_PID"].flatMap(Int32.init), processID > 0,
              let sessionID = environment["CLAUDE_CODE_SESSION_ID"], !sessionID.isEmpty
        else { throw .noSession }
        var issue: IssueReport?
        if let key = options["--key"] {
            do {
                issue = try IssueReport(key: key, title: options["--title"], address: options["--url"])
            } catch {
                throw .issue(error)
            }
        }
        self.target = target
        report = HookEvent(issue: issue, sessionID: sessionID, processID: processID)
    }
}

/// Why the hook tool's `topic` command was refused.
public enum TopicCommandError: Error, Equatable, Sendable {
    /// The arguments are not the command's form.
    case usage
    /// `--target`, or `DONTBURN_TARGET` without it, names neither `dev` nor `release`.
    case target
    /// The command does not run inside a Claude Code session, as for ``IssueCommandError/noSession``.
    case noSession
    /// The sentence is empty once trimmed, longer than
    /// ``IssueReport/maximumTitleLength``, or holds a control or invisible
    /// character, as a title the `issue` command refuses.
    case topic
}

/// The hook tool's `topic` command, with which a session's agent says in one
/// sentence what it works on while the session has no issue.
///
/// Its form is `topic <sentence> [--target dev|release]`, the target at most
/// once and anywhere. The sentence's words, which do not start with `-`, are
/// joined with spaces, and checked as the `issue` command checks a title.
/// The target and the session are found as for ``IssueCommand``. There is no
/// form to clear it: a new sentence takes its place, an issue goes before it,
/// and a `/clear` starts the session without one.
public struct TopicCommand: Sendable {
    /// The build the report goes to.
    public let target: HookTarget
    /// The message for the app.
    public let report: HookEvent

    /// The command `arguments`, which follow `topic`, run with `environment`.
    ///
    /// Throws the first ``TopicCommandError`` it finds, in the order usage,
    /// target, session, topic.
    public init(arguments: [String], environment: [String: String]) throws(TopicCommandError) {
        var words: [String] = []
        var targetName: String?
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            guard argument == "--target" else {
                guard !argument.hasPrefix("-") else { throw .usage }
                words.append(argument)
                continue
            }
            guard targetName == nil, let name = rest.popFirst() else { throw .usage }
            targetName = name
        }
        guard !words.isEmpty else { throw .usage }
        guard let target = HookTarget(arguments: targetName.map { ["--target", $0] } ?? [], environment: environment)
        else { throw .target }
        guard let processID = environment["CLAUDE_PID"].flatMap(Int32.init), processID > 0,
              let sessionID = environment["CLAUDE_CODE_SESSION_ID"], !sessionID.isEmpty
        else { throw .noSession }
        guard let topic = IssueReport.shownTitle(words.joined(separator: " ")) else { throw .topic }
        self.target = target
        report = HookEvent(topic: topic, sessionID: sessionID, processID: processID)
    }
}

/// Where the hook tool sends events, issue and topic reports and the requests of its
/// `run` and `status` commands to the app: a Unix datagram socket in the
/// folder named after the app's bundle identifier, so each build has its own.
public enum HookChannel {
    /// The socket's file name, next to the stores.
    public static let fileName = "Hook.socket"

    /// The socket of the build with `bundleIdentifier`, in its folder inside `applicationSupport`.
    ///
    /// Only builds the URL. Nothing is read or created on disk.
    public static func url(bundleIdentifier: String, applicationSupport: URL) -> URL {
        StoreLocation.directory(bundleIdentifier: bundleIdentifier, applicationSupport: applicationSupport)
            .appending(path: fileName, directoryHint: .notDirectory)
    }
}

/// Why a Unix socket address cannot be made.
public enum UnixSocketAddressError: Error, Equatable, Sendable {
    /// The path does not fit a socket address, which holds 103 bytes and a closing zero.
    case pathTooLong
    /// The path is empty or holds a zero byte.
    case invalidPath
}

/// The address of a Unix socket at a path, checked to fit.
public struct UnixSocketAddress: Sendable {
    private var address = sockaddr_un()

    /// The address of the socket at `path`.
    ///
    /// Throws ``UnixSocketAddressError/pathTooLong`` when `path` takes more
    /// than 103 bytes in UTF-8, and ``UnixSocketAddressError/invalidPath``
    /// when it is empty or holds a zero byte.
    public init(path: String) throws {
        let bytes = Array(path.utf8)
        guard !bytes.isEmpty, !bytes.contains(0) else { throw UnixSocketAddressError.invalidPath }
        try withUnsafeMutableBytes(of: &address.sun_path) { field in
            // One byte stays zero to end the path.
            guard bytes.count < field.count else { throw UnixSocketAddressError.pathTooLong }
            field.copyBytes(from: bytes)
        }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    }

    /// The address a datagram came from, as `recvfrom` gave it in `sender`
    /// and `length`, or `nil` when the sender bound no path, so no answer can
    /// go back. The hook tool's events and issue reports bind none. Its `run`
    /// and `status` commands bind one, to wait for the app's answer there.
    public init?(sender: sockaddr_un, length: socklen_t) {
        let pathStart = MemoryLayout<sockaddr_un>.offset(of: \.sun_path) ?? 2
        guard Int(length) > pathStart, sender.sun_family == sa_family_t(AF_UNIX), sender.sun_path.0 != 0 else {
            return nil
        }
        address = sender
    }

    /// Calls `body` with the address as the socket calls take it, and its length.
    public func withSocketAddress<Result>(
        _ body: (UnsafePointer<sockaddr>, socklen_t) throws -> Result,
    ) rethrows -> Result {
        try withUnsafePointer(to: address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                try body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}
