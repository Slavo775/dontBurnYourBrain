@testable import DontBurnCore
import Foundation
import Testing

// Card #213: what the hook tool's `topic` command accepts from a session's
// agent, what the app accepts again when the report arrives, and the branch
// the hook tool adds to Claude Code's events. Sentences are invented.

/// The tool's environment inside the Acme session's Bash tool.
private let session = ["CLAUDE_PID": "30002", "CLAUDE_CODE_SESSION_ID": HookLine.acme]

private let sentence = "Fix the checkout redirect loop"

/// A message for the Acme session with `fields`, named `name`.
private func message(_ fields: [String: Any], name: String = HookEvent.topicReportName) throws -> Data {
    let object: [String: Any] = ["hook_event_name": name, "session_id": HookLine.acme, "claude_pid": 30002]
    return try JSONSerialization.data(withJSONObject: object.merging(fields) { $1 })
}

// MARK: - The command

@Test func `topic reports the sentence for the environment's session, its words joined, the target anywhere`() throws {
    let forms = [
        [sentence], ["Fix", "the", "checkout", "redirect", "loop"], ["Fix the", "checkout redirect loop"],
        [sentence, "--target", "release"], ["--target", "release", sentence],
        ["Fix the", "--target", "release", "checkout redirect loop"],
    ]
    for arguments in forms {
        let command = try TopicCommand(arguments: arguments, environment: session)

        #expect(command.target == .release)
        #expect(command.report.name == HookEvent.topicReportName)
        #expect(command.report.sessionID == HookLine.acme)
        #expect(command.report.processID == 30002)
        #expect(command.report.topic == sentence)
        #expect(command.report.issue == nil)
    }
}

@Test func `the sentence is trimmed, and one of exactly 255 characters is taken`() throws {
    let longest = String(repeating: "a", count: IssueReport.maximumTitleLength)

    #expect(try TopicCommand(arguments: ["  \(sentence)\n"], environment: session).report.topic == sentence)
    #expect(try TopicCommand(arguments: [longest], environment: session).report.topic == longest)
}

@Test(arguments: [
    ([], [:]),
    ([], ["DONTBURN_TARGET": "release"]),
    (["--target", "release"], ["DONTBURN_TARGET": "dev"]),
] as [([String], [String: String])])
func `the topic goes to release when nothing names dev`(target: [String], variables: [String: String]) throws {
    let command = try TopicCommand(arguments: [sentence] + target, environment: session.merging(variables) { $1 })

    #expect(command.target == .release)
}

@Test(arguments: [
    ([], ["DONTBURN_TARGET": "dev"]),
    (["--target", "dev"], [:]),
    (["--target", "dev"], ["DONTBURN_TARGET": "release"]),
] as [([String], [String: String])])
func `the topic goes to dev when --target names it, or DONTBURN_TARGET does without it`(
    target: [String], variables: [String: String],
) throws {
    let command = try TopicCommand(arguments: [sentence] + target, environment: session.merging(variables) { $1 })

    #expect(command.target == .dev)
}

@Test(arguments: [
    [], ["--target", "dev"], ["--clear"], [sentence, "--clear"], ["-x", sentence], ["--version"], ["--help"],
    [sentence, "--target"], [sentence, "--target", "dev", "--target", "dev"], ["--key", "ACM-412"],
    ["-"], ["--target=dev", sentence],
])
func `arguments outside the command's form are refused as usage`(arguments: [String]) {
    #expect(throws: TopicCommandError.usage) { try TopicCommand(arguments: arguments, environment: session) }
}

@Test(arguments: [["--target", "staging"], ["--target", ""], ["--target", "Dev"]])
func `a target that names neither dev nor release is refused`(target: [String]) {
    #expect(throws: TopicCommandError.target) {
        try TopicCommand(arguments: [sentence] + target, environment: session)
    }
    #expect(throws: TopicCommandError.target) {
        try TopicCommand(arguments: [sentence], environment: session.merging(["DONTBURN_TARGET": "staging"]) { $1 })
    }
}

@Test(arguments: [
    [:],
    ["CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "30002"],
    ["CLAUDE_PID": "30002", "CLAUDE_CODE_SESSION_ID": ""],
    ["CLAUDE_PID": "0", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "-30002", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "2147483648", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
])
func `outside a Claude Code session the topic is refused`(environment: [String: String]) {
    #expect(throws: TopicCommandError.noSession) { try TopicCommand(arguments: [sentence], environment: environment) }
}

@Test(arguments: [
    "   ", "\n", String(repeating: "a", count: IssueReport.maximumTitleLength + 1),
    "Fix the\u{202E} redirect", "Fix the\u{0} redirect", "Fix\nthe redirect", "Fix the \u{E0041}redirect",
])
func `a sentence that is blank, too long, or holds a control or invisible character is refused`(text: String) {
    #expect(throws: TopicCommandError.topic) { try TopicCommand(arguments: [text], environment: session) }
}

@Test func `the first error found is named, in the order usage, target, session, topic`() {
    let none: [String: String] = [:]

    #expect(throws: TopicCommandError.usage) { try TopicCommand(arguments: ["   ", "--target"], environment: none) }
    #expect(throws: TopicCommandError.target) {
        try TopicCommand(arguments: ["   ", "--target", "staging"], environment: none)
    }
    #expect(throws: TopicCommandError.noSession) { try TopicCommand(arguments: ["   "], environment: none) }
}

// MARK: - The app checks again

@Test func `a topic the tool sends is the topic the app reads, trimmed`() throws {
    let command = try TopicCommand(arguments: [sentence], environment: session)

    #expect(try HookEvent.decode(JSONEncoder().encode(command.report)) == command.report)
    #expect(try HookEvent.decode(message(["dontburn_topic": "  \(sentence) "])).topic == sentence)
}

@Test(arguments: [
    [:], ["dontburn_topic": ""], ["dontburn_topic": "   "], ["dontburn_topic": 7], ["dontburn_topic": [sentence]],
    ["dontburn_topic": String(repeating: "a", count: IssueReport.maximumTitleLength + 1)],
    ["dontburn_topic": "Fix the\u{202E} redirect"],
    ["dontburn_topic": sentence, "dontburn_issue": ["key": "ACM-412"]],
] as [[String: any Sendable]])
func `a topic report without a topic the tool would send is refused`(fields: [String: any Sendable]) {
    #expect(throws: HookEventError.malformed) { try HookEvent.decode(message(fields)) }
}

@Test(arguments: [HookEvent.issueReportName, "SessionStart", "UserPromptSubmit", "Stop", "Made-up event"])
func `a topic under any other name than the report's is refused`(name: String) {
    #expect(throws: HookEventError.malformed) {
        try HookEvent.decode(message(["dontburn_topic": sentence], name: name))
    }
}

@Test func `an event from Claude Code never carries a topic or a branch, nor the topic report's name`() throws {
    let environment = ["CLAUDE_PID": "30002"]
    let stop = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": "Stop", "session_id": HookLine.acme, "dontburn_topic": sentence,
        "dontburn_branch": "feat/ACM-412-checkout-redirect",
    ])
    let named = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": HookEvent.topicReportName, "session_id": HookLine.acme, "dontburn_topic": sentence,
    ])

    let event = try HookEvent(claudeEvent: stop, environment: environment) { _ in nil }
    #expect(event.topic == nil)
    #expect(event.branch == nil)
    let sent = try #require(String(bytes: JSONEncoder().encode(event), encoding: .utf8))
    #expect(!sent.contains("dontburn_topic"))
    #expect(!sent.contains("dontburn_branch"))
    #expect(throws: HookEventError.malformed) {
        try HookEvent(claudeEvent: named, environment: environment) { _ in nil }
    }
}

// MARK: - The branch on an event

@Test func `the branch the tool adds to an event is read by the app`() throws {
    let event = try HookLine.event("UserPromptSubmit", ["dontburn_branch": "feat/ACM-412-checkout-redirect"])

    #expect(event.branch == "feat/ACM-412-checkout-redirect")
}

@Test(arguments: [
    "", "feat/two words", "feat/a..b", "feat\u{202E}x", String(repeating: "a", count: GitBranch.maximumLength + 1),
])
func `a branch the app refuses is dropped, and the event still counts`(branch: String) throws {
    let event = try HookLine.event("UserPromptSubmit", ["dontburn_branch": branch])

    #expect(event.branch == nil)
    #expect(event.name == "UserPromptSubmit")
}

@Test func `a branch that is not text makes the event the wrong shape, as any other field would`() {
    #expect(throws: HookEventError.malformed) { try HookLine.event("UserPromptSubmit", ["dontburn_branch": 7]) }
}

// MARK: - The session's topic

@Test func `a topic from another process than the session's, or for no session, changes nothing`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    let other = try TopicCommand(
        arguments: [sentence], environment: ["CLAUDE_PID": "39999", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    )
    let unknown = try TopicCommand(
        arguments: [sentence], environment: ["CLAUDE_PID": "30002", "CLAUDE_CODE_SESSION_ID": HookLine.globex],
    )

    try replay.store.receive(JSONEncoder().encode(other.report), at: HookLine.time(10))
    try replay.store.receive(JSONEncoder().encode(unknown.report), at: HookLine.time(20))

    #expect(replay.session()?.topic == nil)
    #expect(replay.store.sessions.count == 1)
}

@Test func `a new topic takes the old one's place, and the session's branch follows each event`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup", "dontburn_branch": "feat/ACM-412-checkout-redirect"])
    let first = try TopicCommand(arguments: [sentence], environment: session)
    let second = try TopicCommand(arguments: ["Write the order history tests"], environment: session)
    try replay.store.receive(JSONEncoder().encode(first.report), at: HookLine.time(10))
    try replay.store.receive(JSONEncoder().encode(second.report), at: HookLine.time(20))
    #expect(replay.session()?.topic == "Write the order history tests")
    #expect(replay.session()?.branch == "feat/ACM-412-checkout-redirect")

    try replay.send(30, "PostToolUse", ["dontburn_branch": "main"])
    #expect(replay.session()?.branch == "main")
    try replay.send(40, "PostToolUse")
    #expect(replay.session()?.branch == nil)
    #expect(replay.session()?.topic == "Write the order history tests")
}
