import Foundation

/// What tells the owner's assistant to start a block or a break with the
/// hook tool's `run` command: the text he pastes into its instructions, shown
/// in Settings, General, to copy. The app writes it nowhere.
///
/// The text stays English and outside the string catalog, because agents read
/// it, as ``IssueInstruction``'s does.
public struct OutsideCommandInstruction: Equatable, Sendable {
    /// The instruction. It holds this Mac's path, so it stays out of shared files.
    public let text: String

    /// The instruction for the hook tool at `toolPath`, which sends to
    /// `target`, in the app named `appName`, or `nil` when ``HookCommand``
    /// refuses `toolPath`.
    ///
    /// The path is quoted as in ``HookCommand``, and the command's name comes
    /// right after it, because the tool takes it only as its first argument.
    /// The Dev build's commands end in `--target dev`.
    public init?(toolPath: String, target: HookTarget, appName: String) {
        // A refused path gives no instruction, as for the issue reports.
        guard let command = try? HookCommand(toolPath: toolPath, target: target) else { return nil }
        let option = target == .dev ? " --target dev" : ""
        text = """
        \(appName) keeps the user's time blocks and breaks. When the user asks you to start, change or end one, \
        run one command:
        \(command.quotedPath) run "<command>"\(option)
        <command> is the app's short form:
        - a block: a workspace's name, then a length, such as "acme 2h", "globex 45m" or "acme 1h30"; \
        an issue key may follow the length, such as "acme 2h ACM-412"
        - a break: "break 15" for 15 minutes, or "break" for the one that is due; during a break, "break" ends it
        - "+15" adds 15 minutes, and "pause", "resume" and "end" act on the running block
        To see what is running: \(command.quotedPath) status\(option)
        Run a command only when the user asks for it, one at a time. \
        Each prints what the app did, or why it refused. \
        When it refuses, tell the user why, and never retry with a guess.
        """
    }
}
