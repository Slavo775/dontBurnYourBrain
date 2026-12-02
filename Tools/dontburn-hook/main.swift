import Darwin
import DontBurnCore
import Foundation

// Claude Code runs this tool as a hook, with one event on standard input. It
// sends the trimmed event to the running app and is gone. In hook mode it
// prints nothing, because Claude Code puts what a hook prints into the
// session's context, and it always exits 0 at once, so a session never waits
// for the app or fails because of it. See "Release and Dev" in
// docs/spikes/claude-hook.md.
//
// A session's agent runs `dontburn-hook issue …` to say which issue the
// session works on. That command reads no standard input, prints one line on
// standard error and exits 64 when it is refused, so the agent sees why, and
// otherwise prints nothing and exits 0 at once, sent or not.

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
      let event = try? HookEvent(claudeEvent: input, environment: environment, tty: TerminalDevice.name(ofProcess:)),
      let message = try? JSONEncoder().encode(event)
else { exit(0) }
send(message, to: target)
exit(0)
