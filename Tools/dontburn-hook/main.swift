import Darwin
import DontBurnCore
import Foundation

// Claude Code runs this tool as a hook, with one event on standard input. It
// sends the trimmed event to the running app and is gone. In hook mode it
// prints nothing, because Claude Code puts what a hook prints into the
// session's context, and it always exits 0 at once, so a session never waits
// for the app or fails because of it. See "Release and Dev" in
// docs/spikes/claude-hook.md. It adds the branch checked out in the event's
// folder, read from the one line of git's HEAD, and runs no command.
//
// A session's agent runs `dontburn-hook issue …` to say which issue the
// session works on, and `dontburn-hook topic "…"` to say in one sentence what
// it works on without one. These commands read no standard input, print one
// line on standard error and exit 64 when refused, so the agent sees why, and
// otherwise print nothing and exit 0 at once, sent or not.
//
// The owner's assistant runs `dontburn-hook run "<command>"` to start a block
// or a break, in the command bar's grammar, and `dontburn-hook status` to ask
// what is running. They read no standard input and wait up to two seconds for
// the app's answer, which they print as one line: on standard output with
// exit 0 when the app took the request, on standard error with exit 1 when it
// refused it, as while "Commands from outside" is off. Bad arguments exit 64,
// and an app that is not running, does not answer, or listens to nobody
// because it has neither a hook nor that switch on, exits 69, each with one
// line on standard error.

let arguments = Array(CommandLine.arguments.dropFirst())
/// The Info.plist built into the binary: the tool's version, and the app's
/// two bundle identifiers, all from project.yml.
let info = Bundle.main.infoDictionary ?? [:]
let environment = ProcessInfo.processInfo.environment

/// Sends `message` to the app of `target` without waiting. Every failure,
/// such as no app listening, is ignored: the message is simply lost.
@MainActor
func send(_ message: Data, to target: HookTarget) {
    guard let bundleIdentifier = target.bundleIdentifier(in: info),
          let address = try? UnixSocketAddress(path: HookChannel.url(
              bundleIdentifier: bundleIdentifier,
              applicationSupport: .applicationSupportDirectory,
          ).path(percentEncoded: false))
    else { return }
    let socket = Darwin.socket(AF_UNIX, SOCK_DGRAM, 0)
    guard socket >= 0 else { return }
    defer { close(socket) }
    // A datagram may not be larger than the send buffer, 2048 bytes by default.
    var bufferSize = Int32(HookEvent.maximumSize)
    setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &bufferSize, socklen_t(MemoryLayout<Int32>.size))
    _ = message.withUnsafeBytes { bytes in
        address.withSocketAddress { sendto(socket, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, $1) }
    }
}

/// What the agent reads when the `issue` command is refused. It never holds
/// the title or the address, which may be the owner's employer's data.
func explanation(of error: IssueCommandError) -> String {
    switch error {
    case .usage:
        "usage: dontburn-hook issue --key <key> [--title <title>] [--url <https address>] [--target dev|release]"
            + ", or dontburn-hook issue --clear [--target dev|release]"
    case .target: "the target must be dev or release"
    case .noSession: "run it from a Claude Code session, which sets CLAUDE_PID and CLAUDE_CODE_SESSION_ID"
    case .issue(.key):
        "the key must be 1 to \(IssueReport.maximumKeyLength) ASCII letters, digits or - _ # . /"
    case .issue(.title):
        "the title must be at most \(IssueReport.maximumTitleLength) characters,"
            + " with no control or invisible characters"
    case .issue(.address):
        "the address must be an https address with a host and no user name,"
            + " at most \(IssueReport.maximumAddressLength) characters"
    }
}

/// What the agent reads when the `topic` command is refused. It never holds
/// the sentence.
func explanation(of error: TopicCommandError) -> String {
    switch error {
    case .usage: "usage: dontburn-hook topic \"<one sentence>\" [--target dev|release]"
    case .target: "the target must be dev or release"
    case .noSession: "run it from a Claude Code session, which sets CLAUDE_PID and CLAUDE_CODE_SESSION_ID"
    case .topic:
        "the sentence must be 1 to \(IssueReport.maximumTitleLength) characters,"
            + " with no control or invisible characters"
    }
}

/// Why the app gave no answer, in words for the terminal.
struct Unanswered: Error {
    let reason: String
}

/// Why a request could not be sent to `app`, from the `errno` code of the send.
func unsent(to app: String, error: Int32) -> Unanswered {
    // No socket file, or one a copy that crashed left behind. An app without a hook listens only
    // while commands from outside are on, so both read the same from here.
    guard error == ENOENT || error == ECONNREFUSED else { return Unanswered(reason: "\(app) cannot be reached") }
    return Unanswered(reason: "\(app) is not running, or \"Commands from outside\" is off in its Settings, General")
}

/// Sends `request` to the app of `target` and waits up to two seconds for its
/// answer, from a socket of the tool's own in a new folder that only this user
/// can open, which it removes again.
@MainActor
func ask(_ request: OutsideRequest, of target: HookTarget) -> Result<OutsideAnswer, Unanswered> {
    let app = "the \(target.rawValue) app"
    // Every failure here ends the same way, with the line it returns, so each `try?` is enough.
    guard let bundleIdentifier = target.bundleIdentifier(in: info),
          let address = try? UnixSocketAddress(path: HookChannel.url(
              bundleIdentifier: bundleIdentifier,
              applicationSupport: .applicationSupportDirectory,
          ).path(percentEncoded: false))
    else { return .failure(Unanswered(reason: "the tool does not know where \(app) listens")) }
    let folderTemplate = FileManager.default.temporaryDirectory.appending(path: "dontburn-hook.XXXXXX")
    var folderPath = Array(folderTemplate.path(percentEncoded: false).utf8CString)
    // mkdtemp makes the folder with mode 0700, so only this user can send into it.
    guard mkdtemp(&folderPath) != nil, let folder = String(utf8String: folderPath) else {
        return .failure(Unanswered(reason: "no folder for the answer"))
    }
    defer { rmdir(folder) }
    let path = folder + "/answer"
    let socket = Darwin.socket(AF_UNIX, SOCK_DGRAM, 0)
    guard socket >= 0, let own = try? UnixSocketAddress(path: path),
          own.withSocketAddress({ bind(socket, $0, $1) }) == 0
    else {
        if socket >= 0 {
            close(socket)
        }
        return .failure(Unanswered(reason: "no socket for the answer"))
    }
    defer {
        close(socket)
        unlink(path)
    }
    // A datagram may not be larger than the send buffer, 2048 bytes by default, and the answer needs room.
    var sendSize = Int32(HookEvent.maximumSize), receiveSize = Int32(2 * OutsideAnswer.maximumSize)
    var timeout = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &sendSize, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &receiveSize, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let message = request.message
    let sent = message.withUnsafeBytes { bytes in
        address.withSocketAddress { sendto(socket, bytes.baseAddress, bytes.count, MSG_DONTWAIT, $0, $1) }
    }
    guard sent == message.count else {
        return .failure(unsent(to: app, error: errno))
    }
    var buffer = [UInt8](repeating: 0, count: OutsideAnswer.maximumSize + 1)
    let count = recv(socket, &buffer, buffer.count, 0)
    guard count >= 0 else {
        // The request went out, so a busy app may still take it after the tool gave up.
        let unsure = request == .status ? "" : "; it may still have taken the command, so check with status first"
        return .failure(Unanswered(reason: "\(app) did not answer within 2 seconds\(unsure)"))
    }
    guard let answer = OutsideAnswer(message: Data(buffer[..<count])) else {
        return .failure(Unanswered(reason: "\(app)'s answer could not be read"))
    }
    return .success(answer)
}

/// Prints `line` on standard error after the command's `name`, and exits with `status`.
func fail(_ name: String, _ line: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("\(name): \(line)\n".utf8))
    exit(status)
}

if let name = arguments.first, name == "run" || name == "status" {
    let command: OutsideCommandLine
    do {
        command = try OutsideCommandLine(arguments: arguments, environment: environment)
    } catch {
        let reason = switch error {
        case .usage:
            "usage: dontburn-hook run \"<command>\" [--target dev|release]"
                + ", or dontburn-hook status [--target dev|release]"
        case .target: "the target must be dev or release"
        case let .text(refusal): refusal.text
        }
        fail("dontburn-hook \(name)", reason, status: EX_USAGE)
    }
    switch ask(command.request, of: command.target) {
    case let .success(answer) where answer.isRefused:
        fail("dontburn-hook \(name)", answer.text, status: 1)
    case let .success(answer):
        print(answer.text)
        exit(0)
    case let .failure(unanswered):
        fail("dontburn-hook \(name)", unanswered.reason, status: EX_UNAVAILABLE)
    }
}

if arguments.first == "issue" {
    do {
        let command = try IssueCommand(arguments: Array(arguments.dropFirst()), environment: environment)
        // Failing to encode a value built from checked text is not expected, and loses only this report.
        if let message = try? JSONEncoder().encode(command.report) {
            send(message, to: command.target)
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("dontburn-hook issue: \(explanation(of: error))\n".utf8))
        exit(EX_USAGE)
    }
}

if arguments.first == "topic" {
    do {
        let command = try TopicCommand(arguments: Array(arguments.dropFirst()), environment: environment)
        // Failing to encode a value built from checked text is not expected, and loses only this report.
        if let message = try? JSONEncoder().encode(command.report) {
            send(message, to: command.target)
        }
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("dontburn-hook topic: \(explanation(of: error))\n".utf8))
        exit(EX_USAGE)
    }
}

if arguments.contains("--version") {
    let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
    let build = info["CFBundleVersion"] as? String ?? "unknown"
    print("dontburn-hook \(version) (\(build))")
    exit(0)
}

// Every failure ends the same way, with nothing sent and exit status 0, so each `try?` is enough.
guard let target = HookTarget(arguments: arguments, environment: environment),
      // One byte more than the limit tells an event that is too large without reading all of it.
      let input = try? FileHandle.standardInput.read(upToCount: HookEvent.maximumClaudeEventSize + 1),
      var event = try? HookEvent(claudeEvent: input, environment: environment, tty: TerminalDevice.name(ofProcess:))
else { exit(0) }
// Only an absolute folder, so a relative one is never read against the tool's own.
event.branch = event.folder.flatMap { $0.hasPrefix("/") ? GitBranch.name(inFolder: URL(filePath: $0)) : nil }
guard let message = try? JSONEncoder().encode(event) else { exit(0) }
send(message, to: target)
exit(0)
