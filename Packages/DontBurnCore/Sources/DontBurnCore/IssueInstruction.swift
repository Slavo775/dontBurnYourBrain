import Foundation

/// What tells a session's agent to report the issue it works on with the hook
/// tool's `issue` command, and what it works on without one with its `topic`
/// command: the text the user pastes into the agent's instructions, and the
/// permission entries that let the agent run both commands without asking
/// each time. The app writes neither anywhere.
///
/// The text stays English and outside the string catalog, because agents read
/// it, and the trials of cards #107 and #141 measured this wording. The key is
/// quoted, because a shell reads an unquoted Trello key such as `#44` as a comment.
public struct IssueInstruction: Equatable, Sendable {
    /// The instruction, for the user's own instructions, such as `CLAUDE.md`
    /// in the profile folder. It holds this Mac's path, so it stays out of shared files.
    public let text: String
    /// The entry for `permissions.allow` in a Claude Code settings file, as a
    /// JSON string, such as `"Bash('/path/to/dontburn-hook' issue *)"`.
    public let allowEntry: String
    /// The entry for the `topic` command, built as ``allowEntry``, such as
    /// `"Bash('/path/to/dontburn-hook' topic *)"`.
    public let topicAllowEntry: String

    /// Both entries, one per line, with the comma a JSON list needs between
    /// them, as the user pastes them under `permissions.allow`.
    public var allowEntries: String {
        allowEntry + ",\n" + topicAllowEntry
    }

    /// The instruction for the hook tool at `toolPath`, which reports to
    /// `target`, in the app named `appName`, or `nil` when ``HookCommand``
    /// refuses `toolPath`.
    ///
    /// The path is quoted as in ``HookCommand``, and `issue` or `topic` comes
    /// right after it, because the tool takes the command only as its first
    /// argument. The `topic` sentence ends the text, after the measured wording.
    public init?(toolPath: String, target: HookTarget, appName: String) {
        // A refused path gives no instruction. Settings, Sessions names the reason already.
        guard let command = try? HookCommand(toolPath: toolPath, target: target) else { return nil }
        let issue = command.quotedPath + (target == .dev ? " issue --target dev" : " issue")
        let topic = command.quotedPath + (target == .dev ? " topic --target dev" : " topic")
        text = """
        \(appName) shows which issue this session works on. Tell it with these commands:
        \(issue) --key "<KEY>" [--title "<title>"] [--url <https address>]
        \(issue) --clear
        Report right away when the user names an issue key, such as ACM-412 or #44 for Trello card 44, \
        or the task makes one clear. \
        Add --title and --url only when the user gave them; never invent them. \
        Report again when the work moves to another issue. \
        Clear only when the user says the issue is done or dropped, never just because you finished a task. \
        Never guess a key and never ask for one: with no key, run nothing. \
        Both commands print nothing on success. \
        When you work without a ticket, report instead in one sentence what you are solving with \
        \(topic) "<sentence>", which prints nothing on success too.
        """
        allowEntry = JSONValue.string("Bash(\(command.quotedPath) issue *)").formatted
        topicAllowEntry = JSONValue.string("Bash(\(command.quotedPath) topic *)").formatted
    }
}
