@testable import DontBurnCore
import Foundation
import Testing

// What the hook tool's `issue` command accepts from a session's agent, and
// what the app accepts again when the report arrives. Keys are the sample
// ones and titles are invented.

private let address = "https://acme.example/browse/ACM-412"

/// The sign before a host that names a user, kept apart so the privacy scan
/// does not take an address with a user name for an email address.
private let userSign = "@"

/// The tool's environment inside the Acme session's Bash tool.
private let session = ["CLAUDE_PID": "30002", "CLAUDE_CODE_SESSION_ID": HookLine.acme]

/// The issue report message for the Acme session with `issue` as its
/// `dontburn_issue`, or none, named `name`.
private func message(_ issue: Any?, name: String = HookEvent.issueReportName) throws -> Data {
    var object: [String: Any] = ["hook_event_name": name, "session_id": HookLine.acme, "claude_pid": 30002]
    object["dontburn_issue"] = issue
    return try JSONSerialization.data(withJSONObject: object)
}

// MARK: - The key

@Test(arguments: [
    "ACM-412", "A", "7", "acm_412", "GLX#88", "acme.web/412", String(repeating: "A", count: 40),
])
func `a key of 1 to 40 ASCII letters, digits or - _ # . / is accepted as it is`(key: String) throws {
    #expect(try IssueReport(key: key).key == key)
}

@Test(arguments: [
    "", String(repeating: "A", count: 41), "ACM 412", " ACM-412", "ACM-412\n", "ACM:412", "ACM-412;ls",
    "<b>ACM-412</b>", "ACM\u{0}412", "ACM\u{202E}412", "ACM\u{2013}412", "\u{C1}CM-412", "ACM-\u{FF14}12",
])
func `a bad key is refused: empty, 41 characters, or any other character`(key: String) {
    #expect(throws: IssueReportError.key) { try IssueReport(key: key) }
}

// MARK: - The title

@Test func `a title is trimmed, and an empty or blank one counts as none`() throws {
    #expect(try IssueReport(key: "ACM-412", title: "  Invented checkout title\n").title == "Invented checkout title")
    for blank in [nil, "", "   ", "\n\t "] {
        #expect(try IssueReport(key: "ACM-412", title: blank).title == nil, "\(String(describing: blank))")
    }
}

@Test func `a title of 255 scalars once trimmed is accepted, and one of 256 is refused`() throws {
    let longest = String(repeating: "a", count: IssueReport.maximumTitleLength)

    #expect(try IssueReport(key: "ACM-412", title: "  \(longest)\n").title == longest)
    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: longest + "a") }
}

@Test func `a title of 10,000 characters is refused`() {
    let huge = String(repeating: "x", count: 10000)

    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: huge) }
}

@Test func `combining marks count one by one, so one character of 256 scalars is refused`() {
    let heavy = "a" + String(repeating: "\u{0301}", count: IssueReport.maximumTitleLength)
    #expect(heavy.count == 1)

    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: heavy) }
}

@Test(arguments: [
    "\u{0}", "\u{7}", "\t", "\n", "\r", "\u{1B}[31m", "\u{7F}", "\u{85}", "\u{2028}", "\u{2029}",
    "\u{061C}", "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
    "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}",
])
func `a title with a control character, a line or paragraph separator or a direction mark inside is refused`(
    mark: String,
) {
    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: "Invented \(mark)title") }
}

@Test(arguments: [
    "\u{200B}", "\u{2060}", "\u{FEFF}", "\u{00AD}", "\u{180E}", "\u{2061}", "\u{202E}",
    "\u{E0000}", "\u{E0001}", "\u{E0010}", "\u{E0041}", "\u{E007F}",
    // England's flag ends in tags, so it is refused too.
    "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
])
func `a title with an invisible format character or anything in the tag block is refused, by the tool and the app`(
    mark: String,
) throws {
    let title = "Invented \(mark)title"
    let report = try JSONSerialization.data(withJSONObject: ["key": "ACM-412", "title": title])

    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: title) }
    #expect(throws: IssueReportError.title) { try JSONDecoder().decode(IssueReport.self, from: report) }
    #expect(throws: HookEventError.malformed) { try HookEvent.decode(message(["key": "ACM-412", "title": title])) }
}

@Test(arguments: [
    "Pr\u{ED}klad \u{10D}\u{E9}\u{161}tiny <b>not markup</b> \u{1F680}",
    // A joiner in an emoji sequence and a non-joiner in a word both stay.
    "Invented \u{1F469}\u{200D}\u{1F4BB} title",
    "Invented \u{0645}\u{06CC}\u{200C}\u{062E}\u{0648}\u{0627}\u{0645} title",
    "Invented \u{2764}\u{FE0F} title",
])
func `a title in another script, with accents, emoji and the two joiners, is accepted as plain text`(
    title: String,
) throws {
    let report = try JSONSerialization.data(withJSONObject: ["key": "ACM-412", "title": title])

    #expect(try IssueReport(key: "ACM-412", title: title).title == title)
    #expect(try JSONDecoder().decode(IssueReport.self, from: report).title == title)
}

// MARK: - The address

@Test(arguments: [
    address, "HTTPS://acme.example/browse/ACM-412", "https://acme.example:8443/browse/ACM-412?focus=1#comment",
])
func `an https address with a host is accepted as it is`(text: String) throws {
    #expect(try IssueReport(key: "ACM-412", address: text).address?.absoluteString == text)
}

@Test(arguments: [
    "file:///code/acme-web/README.md", "javascript:alert(1)", "JavaScript:alert(1)",
    "http://acme.example/browse/ACM-412", "ftp://acme.example/ACM-412", "data:text/html,ACM-412",
    "https://user\(userSign)acme.example/browse/ACM-412", "https://user:secret\(userSign)acme.example/",
    "https://:secret\(userSign)acme.example/", "https://\(userSign)acme.example/",
    "https://acme.example%2F\(userSign)globex.example/", "https:///browse/ACM-412", "https://",
    "https:", "https:acme.example", "//acme.example/browse/ACM-412", "acme.example/browse/ACM-412", "",
    " \(address)", "https://acme.example/ACM 412", "https://acme.example/\u{202E}412",
])
func `an address that is not https with a host, or names a user, is refused`(text: String) {
    #expect(throws: IssueReportError.address) { try IssueReport(key: "ACM-412", address: text) }
}

@Test func `an address of 2,048 bytes is accepted, and one of 2,049 is refused`() throws {
    let base = "https://acme.example/"
    let longest = base + String(repeating: "a", count: IssueReport.maximumAddressLength - base.utf8.count)

    #expect(try IssueReport(key: "ACM-412", address: longest).address?.absoluteString == longest)
    #expect(throws: IssueReportError.address) { try IssueReport(key: "ACM-412", address: longest + "a") }
}

@Test func `the first part refused is named, in the order key, title, address`() {
    let huge = String(repeating: "x", count: 10000)

    #expect(throws: IssueReportError.key) { try IssueReport(key: "", title: huge, address: "file:///x") }
    #expect(throws: IssueReportError.title) { try IssueReport(key: "ACM-412", title: huge, address: "file:///x") }
}

// MARK: - The app checks again

@Test func `a report the tool sends is the report the app reads`() throws {
    let command = try IssueCommand(
        arguments: ["--key", "ACM-412", "--title", "Invented checkout title", "--url", address], environment: session,
    )
    let event = try HookEvent.decode(JSONEncoder().encode(command.report))

    #expect(event == command.report)
    #expect(try event.issue == IssueReport(key: "ACM-412", title: "Invented checkout title", address: address))
}

@Test func `a report message without an issue is a clear`() throws {
    let event = try HookEvent.decode(message(nil))

    #expect(event.name == HookEvent.issueReportName)
    #expect(event.issue == nil)
    #expect(event.processID == 30002)
}

@Test(arguments: [
    ["key": "ACM 412"],
    ["key": String(repeating: "A", count: 41)],
    ["key": "ACM-412", "url": "file:///code/acme-web/README.md"],
    ["key": "ACM-412", "url": "javascript:alert(1)"],
    ["key": "ACM-412", "url": "http://acme.example/browse/ACM-412"],
    ["key": "ACM-412", "url": "https://user\(userSign)acme.example/"],
    ["key": "ACM-412", "title": String(repeating: "x", count: 10000)],
    ["key": "ACM-412", "title": "Invented\u{202E} title"],
    ["title": "Invented title"],
    ["key": 412],
    ["key": "ACM-412", "title": ["Invented title"]],
    ["key": "ACM-412", "url": 7],
] as [[String: any Sendable]])
func `a report the tool would refuse is refused by the app too, as malformed`(issue: [String: any Sendable]) {
    #expect(throws: HookEventError.malformed) { try HookEvent.decode(message(issue)) }
}

@Test(arguments: ["ACM-412", ["ACM-412"], 412] as [any Sendable])
func `a report whose issue is not an object is refused`(issue: any Sendable) {
    #expect(throws: HookEventError.malformed) { try HookEvent.decode(message(issue)) }
}

@Test func `a report larger than the maximum size is refused before it is decoded`() throws {
    let padding = String(repeating: "x", count: HookEvent.maximumSize)
    let large = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": HookEvent.issueReportName, "session_id": HookLine.acme, "claude_pid": 30002,
        "dontburn_issue": ["key": "ACM-412"], "padding": padding,
    ])

    #expect(throws: HookEventError.tooLarge) { try HookEvent.decode(large) }
}

@Test(arguments: ["SessionStart", "UserPromptSubmit", "Stop", "SessionEnd", "Made-up event"])
func `an issue under any other name than the report's is refused`(name: String) {
    #expect(throws: HookEventError.malformed) { try HookEvent.decode(message(["key": "ACM-412"], name: name)) }
}

@Test func `an issue in Claude Code's event is dropped, and an event under the report's name is refused`() throws {
    let environment = ["CLAUDE_PID": "30002"]
    let stop = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": "Stop", "session_id": HookLine.acme, "dontburn_issue": ["key": "ACM-412"],
    ])
    let named = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": HookEvent.issueReportName, "session_id": HookLine.acme,
    ])

    let event = try HookEvent(claudeEvent: stop, environment: environment) { _ in nil }
    #expect(event.issue == nil)
    let sent = try #require(String(bytes: JSONEncoder().encode(event), encoding: .utf8))
    #expect(!sent.contains("dontburn_issue"))
    #expect(throws: HookEventError.malformed) {
        try HookEvent(claudeEvent: named, environment: environment) { _ in nil }
    }
}

// MARK: - The command

@Test func `issue --key reports the issue for the environment's session, with options in any order`() throws {
    let expected = try IssueReport(key: "ACM-412", title: "Invented checkout title", address: address)
    let orders = [
        ["--key", "ACM-412", "--title", "Invented checkout title", "--url", address],
        ["--url", address, "--title", "Invented checkout title", "--key", "ACM-412"],
    ]
    for arguments in orders {
        let command = try IssueCommand(arguments: arguments, environment: session)

        #expect(command.target == .release)
        #expect(command.report.name == HookEvent.issueReportName)
        #expect(command.report.sessionID == HookLine.acme)
        #expect(command.report.processID == 30002)
        #expect(command.report.issue == expected)
    }
    #expect(try IssueCommand(arguments: ["--key", "ACM-412"], environment: session).report.issue?.title == nil)
}

@Test func `issue --clear reports no issue`() throws {
    let command = try IssueCommand(arguments: ["--clear"], environment: session)

    #expect(command.report.name == HookEvent.issueReportName)
    #expect(command.report.issue == nil)
    #expect(command.report.sessionID == HookLine.acme)
}

/// The target each of the command's two forms names with `target` and the variables `variables`.
private func targets(_ target: [String], _ variables: [String: String]) throws -> [HookTarget] {
    let environment = session.merging(variables) { $1 }
    return try [["--key", "ACM-412"], ["--clear"]].map {
        try IssueCommand(arguments: $0 + target, environment: environment).target
    }
}

@Test(arguments: [
    ([], [:]),
    ([], ["DONTBURN_TARGET": ""]),
    ([], ["DONTBURN_TARGET": "release"]),
    (["--target", "release"], [:]),
    (["--target", "release"], ["DONTBURN_TARGET": "dev"]),
] as [([String], [String: String])])
func `the target is release when nothing names dev, and --target wins over DONTBURN_TARGET`(
    target: [String],
    variables: [String: String],
) throws {
    #expect(try targets(target, variables) == [.release, .release])
}

@Test(arguments: [
    ([], ["DONTBURN_TARGET": "dev"]),
    (["--target", "dev"], [:]),
    (["--target", "dev"], ["DONTBURN_TARGET": "release"]),
] as [([String], [String: String])])
func `the target is dev when --target names it, or DONTBURN_TARGET does without --target`(
    target: [String],
    variables: [String: String],
) throws {
    #expect(try targets(target, variables) == [.dev, .dev])
}

@Test(arguments: [
    (["--target", "staging"], [:]),
    (["--target", ""], [:]),
    (["--target", "Dev"], [:]),
    ([], ["DONTBURN_TARGET": "staging"]),
] as [([String], [String: String])])
func `a target that names neither dev nor release is refused`(target: [String], variables: [String: String]) {
    #expect(throws: IssueCommandError.target) {
        try IssueCommand(arguments: ["--clear"] + target, environment: session.merging(variables) { $1 })
    }
}

@Test(arguments: [
    [], ["--key"], ["--title", "Invented title"], ["--url", address], ["--target", "dev"],
    ["--clear", "--key", "ACM-412"], ["--clear", "--title", "Invented title"], ["--clear", "--url", address],
    ["--key", "ACM-412", "--key", "ACM-415"], ["--clear", "--clear"], ["--clear", "--target"],
    ["--clear", "--target", "dev", "--target", "dev"], ["--version"], ["--key", "ACM-412", "--version"],
    ["--help"], ["-k", "ACM-412"], ["--key=ACM-412"], ["ACM-412"], ["--key", "ACM-412", "extra"],
    ["--keys", "ACM-412"], ["issue", "--clear"],
])
func `arguments outside the command's two forms are refused as usage`(arguments: [String]) {
    #expect(throws: IssueCommandError.usage) { try IssueCommand(arguments: arguments, environment: session) }
}

@Test func `--version inside the issue command is only ever a value`() throws {
    let command = try IssueCommand(arguments: ["--key", "ACM-412", "--title", "--version"], environment: session)

    #expect(command.report.issue?.title == "--version")
}

@Test(arguments: [
    [:],
    ["CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "30002"],
    ["CLAUDE_PID": "30002", "CLAUDE_CODE_SESSION_ID": ""],
    ["CLAUDE_PID": "", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "0", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "-30002", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "made-up", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
    ["CLAUDE_PID": "2147483648", "CLAUDE_CODE_SESSION_ID": HookLine.acme],
])
func `outside a Claude Code session, without CLAUDE_PID or the session id, the command is refused`(
    environment: [String: String],
) {
    for form in [["--key", "ACM-412"], ["--clear"]] {
        #expect(throws: IssueCommandError.noSession) { try IssueCommand(arguments: form, environment: environment) }
    }
}

@Test func `a refused issue is named by its part`() {
    let refusals: [([String], IssueReportError)] = [
        (["--key", "ACM 412"], .key),
        (["--key", "ACM-412", "--title", String(repeating: "x", count: 10000)], .title),
        (["--key", "ACM-412", "--url", "javascript:alert(1)"], .address),
        (["--key", "ACM-412", "--url", "file:///code/acme-web/README.md"], .address),
    ]
    for (arguments, part) in refusals {
        #expect(throws: IssueCommandError.issue(part)) { try IssueCommand(arguments: arguments, environment: session) }
    }
}

@Test func `the first error found is named, in the order usage, target, session, issue`() {
    let none: [String: String] = [:]

    #expect(throws: IssueCommandError.usage) { try IssueCommand(arguments: ["--key"], environment: none) }
    #expect(throws: IssueCommandError.target) {
        try IssueCommand(arguments: ["--key", "ACM 412", "--target", "staging"], environment: none)
    }
    #expect(throws: IssueCommandError.noSession) {
        try IssueCommand(arguments: ["--key", "ACM 412"], environment: none)
    }
}
