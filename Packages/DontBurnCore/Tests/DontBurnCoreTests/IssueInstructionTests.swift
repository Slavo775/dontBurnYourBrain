@testable import DontBurnCore
import Foundation
import Testing

private let toolPath = "/Applications/DontBurn.app/Contents/Helpers/dontburn-hook"

/// What every build's text says after its two commands, the wording the trials of cards #107 and #141 measured.
private let rules = """
Report right away when the user names an issue key, such as ACM-412 or #44 for Trello card 44, \
or the task makes one clear. \
Add --title and --url only when the user gave them; never invent them. \
Report again when the work moves to another issue. \
Clear only when the user says the issue is done or dropped, never just because you finished a task. \
Never guess a key and never ask for one: with no key, run nothing. \
Both commands print nothing on success.
"""

/// Paths a shell reads in a special way unless they are quoted.
private let awkwardPaths = [
    "/Volumes/Acme Tools/dontburn-hook",
    "/opt/$HOME/dontburn-hook",
    "/opt/`id`/dontburn-hook",
    "/opt/it's/dontburn-hook",
    "/opt/a\"b\\c;d|e&f*g?(h)/dontburn-hook",
]

/// The words `/bin/sh` reads from `command`, one per line.
private func shellWords(_ command: String) throws -> String? {
    let shell = Process()
    let output = Pipe()
    shell.executableURL = URL(filePath: "/bin/sh")
    shell.arguments = ["-c", "printf '%s\\n' \(command)"]
    shell.environment = [:]
    shell.standardOutput = output
    try shell.run()
    shell.waitUntilExit()
    return String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
}

// MARK: - The text and the entry

@Test func `the dev text names the dev app, and both of its commands report to dev`() throws {
    let instruction = try #require(IssueInstruction(
        toolPath: toolPath, target: .dev, appName: "Don't Burn Your Brain Dev",
    ))

    #expect(instruction.text == """
    Don't Burn Your Brain Dev shows which issue this session works on. Tell it with these commands:
    '\(toolPath)' issue --target dev --key "<KEY>" [--title "<title>"] [--url <https address>]
    '\(toolPath)' issue --target dev --clear
    \(rules) When you work without a ticket, report instead in one sentence what you are solving with \
    '\(toolPath)' topic --target dev "<sentence>", which prints nothing on success too.
    """)
    #expect(instruction.allowEntry == #""Bash('\#(toolPath)' issue *)""#)
    #expect(instruction.topicAllowEntry == #""Bash('\#(toolPath)' topic *)""#)
    #expect(instruction.allowEntries == instruction.allowEntry + ",\n" + instruction.topicAllowEntry)
}

@Test func `the release text names no target, so its commands reach the daily copy`() throws {
    let instruction = try #require(IssueInstruction(
        toolPath: toolPath, target: .release, appName: "Don't Burn Your Brain",
    ))

    #expect(instruction.text == """
    Don't Burn Your Brain shows which issue this session works on. Tell it with these commands:
    '\(toolPath)' issue --key "<KEY>" [--title "<title>"] [--url <https address>]
    '\(toolPath)' issue --clear
    \(rules) When you work without a ticket, report instead in one sentence what you are solving with \
    '\(toolPath)' topic "<sentence>", which prints nothing on success too.
    """)
    #expect(!instruction.text.contains("--target"))
    #expect(instruction.allowEntry == #""Bash('\#(toolPath)' issue *)""#)
    #expect(instruction.allowEntries == """
    "Bash('\(toolPath)' issue *)",
    "Bash('\(toolPath)' topic *)"
    """)
}

@Test func `the entry quotes the path as the command does, and escapes it as JSON`() throws {
    let instruction = try #require(IssueInstruction(
        toolPath: "/opt/it's \"acme\"/dontburn-hook", target: .dev, appName: "Don't Burn Your Brain Dev",
    ))

    // The shell's `'\''` keeps its backslash, which JSON doubles.
    #expect(instruction.allowEntry == #""Bash('/opt/it'\\''s \"acme\"/dontburn-hook' issue *)""#)
    #expect(instruction.topicAllowEntry == #""Bash('/opt/it'\\''s \"acme\"/dontburn-hook' topic *)""#)
}

// MARK: - What the agent runs

@Test(arguments: awkwardPaths, [HookTarget.dev, .release])
func `the shell reads the tool's path, then issue, whatever the path holds`(path: String, target: HookTarget) throws {
    let instruction = try #require(IssueInstruction(toolPath: path, target: target, appName: "Don't Burn Your Brain"))
    let lines = instruction.text.split(separator: "\n").map(String.init)
    try #require(lines.count == 4)
    let report = try #require(lines[1].components(separatedBy: " --key ").first)
    let targetWords = target == .dev ? "--target\ndev\n" : ""

    #expect(try shellWords(report) == "\(path)\nissue\n\(targetWords)")
    #expect(try shellWords(lines[2]) == "\(path)\nissue\n\(targetWords)--clear\n")
}

@Test(arguments: [HookTarget.dev, .release])
func `the shell reads a Trello key whole, because the text quotes it`(target: HookTarget) throws {
    let instruction = try #require(IssueInstruction(
        toolPath: toolPath, target: target, appName: "Don't Burn Your Brain",
    ))
    let lines = instruction.text.split(separator: "\n").map(String.init)
    try #require(lines.count == 4)
    // The optional flags hold `<`, which a shell reads as a redirect, so the line ends at the key.
    let report = try #require(lines[1].components(separatedBy: " [--title").first)
    let words = "\(toolPath)\nissue\n\(target == .dev ? "--target\ndev\n" : "")--key\n"

    #expect(try shellWords(report.replacingOccurrences(of: "<KEY>", with: "#44")) == words + "#44\n")
    // Unquoted, the shell reads `#44` as a comment, and the key never reaches the tool.
    #expect(try shellWords(report.replacingOccurrences(of: "\"<KEY>\"", with: "#44")) == words)
}

@Test(arguments: awkwardPaths, [HookTarget.dev, .release])
func `the permission entry matches both commands the text gives`(path: String, target: HookTarget) throws {
    let instruction = try #require(IssueInstruction(toolPath: path, target: target, appName: "Don't Burn Your Brain"))
    guard case let .string(rule) = try JSONValue(parsing: Data(instruction.allowEntry.utf8)) else {
        Issue.record("The entry is not one JSON string: \(instruction.allowEntry)")
        return
    }
    try #require(rule.hasPrefix("Bash(") && rule.hasSuffix(" *)"))
    let prefix = String(rule.dropFirst("Bash(".count).dropLast(" *)".count))
    let lines = instruction.text.split(separator: "\n").map(String.init)

    let quotedPath = try HookCommand(toolPath: path, target: target).quotedPath
    #expect(prefix == "\(quotedPath) issue")
    #expect(lines[1].hasPrefix(prefix + " "))
    #expect(lines[2].hasPrefix(prefix + " "))
}

/// The topic command the instruction gives, from the path to the quoted sentence.
private func topicCommand(in instruction: IssueInstruction) throws -> String {
    let lines = instruction.text.split(separator: "\n").map(String.init)
    try #require(lines.count == 4)
    let start = try #require(lines[3].range(of: "what you are solving with "))
    let end = try #require(lines[3].range(of: ", which prints nothing on success too.", options: .backwards))
    return String(lines[3][start.upperBound ..< end.lowerBound])
}

@Test(arguments: awkwardPaths, [HookTarget.dev, .release])
func `the shell reads the tool's path, then topic and the sentence whole, whatever the path holds`(
    path: String, target: HookTarget,
) throws {
    let instruction = try #require(IssueInstruction(toolPath: path, target: target, appName: "Don't Burn Your Brain"))
    let command = try topicCommand(in: instruction).replacingOccurrences(of: "<sentence>", with: "Fix the #44 loop")
    let targetWords = target == .dev ? "--target\ndev\n" : ""

    #expect(try shellWords(command) == "\(path)\ntopic\n\(targetWords)Fix the #44 loop\n")
}

@Test(arguments: awkwardPaths, [HookTarget.dev, .release])
func `the topic's permission entry matches the topic command the text gives`(path: String, target: HookTarget) throws {
    let instruction = try #require(IssueInstruction(toolPath: path, target: target, appName: "Don't Burn Your Brain"))
    guard case let .string(rule) = try JSONValue(parsing: Data(instruction.topicAllowEntry.utf8)) else {
        Issue.record("The entry is not one JSON string: \(instruction.topicAllowEntry)")
        return
    }
    try #require(rule.hasPrefix("Bash(") && rule.hasSuffix(" *)"))
    let prefix = String(rule.dropFirst("Bash(".count).dropLast(" *)".count))

    #expect(try prefix == "\(HookCommand(toolPath: path, target: target).quotedPath) topic")
    #expect(try topicCommand(in: instruction).hasPrefix(prefix + " "))
}

// MARK: - A path the hook refuses

@Test(arguments: [
    "", "/", "dontburn-hook", "Helpers/dontburn-hook", "~/bin/dontburn-hook",
    "/opt/acme\n/dontburn-hook", "/opt/acme\t/dontburn-hook", "/opt/acme\u{7F}/dontburn-hook",
    "/private/var/folders/ab/cd/T/AppTranslocation/x/d/DontBurn.app/Contents/Helpers/dontburn-hook",
    "AppTranslocation/dontburn-hook",
], [HookTarget.dev, .release])
func `a tool path the hook command refuses gives no instruction`(path: String, target: HookTarget) {
    #expect(IssueInstruction(toolPath: path, target: target, appName: "Don't Burn Your Brain") == nil)
}

// MARK: - The quoted path

@Test func `the hook command is the quoted path, and only dev adds its target`() throws {
    let path = "/opt/it's/dontburn-hook"
    let release = try HookCommand(toolPath: path, target: .release)
    let dev = try HookCommand(toolPath: path, target: .dev)

    #expect(release.quotedPath == #"'/opt/it'\''s/dontburn-hook'"#)
    #expect(dev.quotedPath == release.quotedPath)
    #expect(release.text == release.quotedPath)
    #expect(dev.text == dev.quotedPath + " --target dev")
}
