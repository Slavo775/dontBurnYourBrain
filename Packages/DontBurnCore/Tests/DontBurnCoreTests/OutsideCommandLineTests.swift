@testable import DontBurnCore
import Foundation
import Testing

// Card #139: the hook tool's `run` and `status` arguments, and the text that
// tells the owner's assistants which of them to use.

private func line(_ arguments: [String], _ environment: [String: String] = [:]) throws -> OutsideCommandLine {
    try OutsideCommandLine(arguments: arguments, environment: environment)
}

// MARK: - run and status

@Test(arguments: [
    ["run", "acme 2h", "--target", "dev"],
    ["run", "acme", "2h", "--target", "dev"],
    ["run", "--target", "dev", "acme 2h"],
    ["run", "acme", "--target", "dev", "2h"],
])
func `run takes a quoted text or loose words, with the option anywhere after it`(arguments: [String]) throws {
    let command = try line(arguments)
    #expect(command.request == .run("acme 2h"))
    #expect(command.target == .dev)
}

@Test func `status takes nothing but the option`() throws {
    #expect(try line(["status", "--target", "dev"]).request == .status)
    #expect(try line(["status", "--target", "dev"]).target == .dev)
    #expect(try line(["status"]).request == .status)
}

@Test(arguments: [
    (["status"], [:]),
    (["status"], ["DONTBURN_TARGET": ""]),
    (["status", "--target", "release"], [:]),
    (["status", "--target", "release"], ["DONTBURN_TARGET": "dev"]),
    (["run", "acme 2h"], ["DONTBURN_TARGET": "release"]),
] as [([String], [String: String])])
func `the target is release unless --target or DONTBURN_TARGET names dev, and --target wins`(
    arguments: [String], environment: [String: String],
) throws {
    #expect(try line(arguments, environment).target == .release)
}

@Test(arguments: [
    (["status"], ["DONTBURN_TARGET": "dev"]),
    (["run", "acme 2h"], ["DONTBURN_TARGET": "dev"]),
    (["status", "--target", "dev"], ["DONTBURN_TARGET": "release"]),
    (["run", "acme 2h", "--target", "dev"], ["DONTBURN_TARGET": "devv"]),
] as [([String], [String: String])])
func `the target is dev when --target or DONTBURN_TARGET names it`(
    arguments: [String], environment: [String: String],
) throws {
    #expect(try line(arguments, environment).target == .dev)
}

@Test(arguments: [
    (["status", "--target", "devv"], [:]),
    (["status", "--target", "Dev"], [:]),
    (["status", "--target", ""], [:]),
    (["status", "--target", "--version"], [:]),
    (["run", "acme 2h", "--target", "staging"], [:]),
    (["status"], ["DONTBURN_TARGET": "devv"]),
    (["status"], ["DONTBURN_TARGET": "DEV"]),
    (["run", "acme 2h"], ["DONTBURN_TARGET": " dev"]),
] as [([String], [String: String])])
func `a target that names neither build is refused, so nothing is sent`(
    arguments: [String], environment: [String: String],
) {
    #expect(throws: OutsideCommandLineError.target) { try line(arguments, environment) }
}

@Test(arguments: [
    [],
    ["run"],
    ["run", "--target", "dev"],
    ["status", "extra"],
    ["status", "acme 2h", "--target", "dev"],
    ["status", "--target"],
    ["run", "acme 2h", "--target"],
    ["run", "acme 2h", "--target", "dev", "--target", "dev"],
    ["run", "acme 2h", "--target", "release", "--target", "dev"],
    ["status", "--target=dev"],
    ["issue", "--clear"],
    ["--target", "dev", "run", "acme 2h"],
    ["Run", "acme 2h"],
])
func `anything but the two commands' forms is a usage error`(arguments: [String]) {
    #expect(throws: OutsideCommandLineError.usage) { try line(arguments) }
}

@Test(arguments: [
    ["run", "acme 2h", "--target=dev"],
    ["run", "-t", "dev", "acme"],
    ["run", "acme", "--target=dev"],
    ["run", "acme 2h", "-target", "dev"],
    ["run", "--Target", "dev", "acme 2h"],
    ["run", "acme 2h", "--", "--target", "dev"],
    ["run", "-", "acme 2h"],
    ["status", "-t", "dev"],
    ["status", "--target=release"],
])
func `a mistyped option is a usage error, so the request goes to no build`(arguments: [String]) {
    #expect(throws: OutsideCommandLineError.usage) { try line(arguments) }
    // Even where DONTBURN_TARGET names dev, so nothing is sent to either build.
    #expect(throws: OutsideCommandLineError.usage) { try line(arguments, ["DONTBURN_TARGET": "dev"]) }
}

@Test func `a word with a dash inside it, or one that starts with a plus, is still text`() throws {
    #expect(try line(["run", "+15"]).request == .run("+15"))
    #expect(try line(["run", "+15", "--target", "dev"]).request == .run("+15"))
    #expect(try line(["run", "acme 2h -t dev", "--target", "dev"]).request == .run("acme 2h -t dev"))
    #expect(try line(["run", "acme-web", "2h", "--target", "dev"]).request == .run("acme-web 2h"))
}

@Test func `a usage error is said before a bad target, and a bad target before a bad text`() {
    #expect(throws: OutsideCommandLineError.usage) { try line(["status", "extra", "--target", "devv"]) }
    #expect(throws: OutsideCommandLineError.target) {
        try line(["run", String(repeating: "a", count: 201), "--target", "devv"])
    }
}

@Test func `a text too long or with hidden characters never leaves the tool`() {
    #expect(throws: OutsideCommandLineError.text(.tooLong)) {
        try line(["run", String(repeating: "a", count: 10000), "--target", "dev"])
    }
    #expect(throws: OutsideCommandLineError.text(.tooLong)) {
        try line(["run", String(repeating: "a", count: 201), "--target", "dev"])
    }
    #expect(throws: OutsideCommandLineError.text(.hiddenCharacters)) {
        try line(["run", "acme\n2h", "--target", "dev"])
    }
    #expect(throws: OutsideCommandLineError.text(.hiddenCharacters)) {
        try line(["run", "acme", "2h\t", "--target", "dev"])
    }
    // Loose words joined by spaces count as one text.
    #expect(throws: OutsideCommandLineError.text(.tooLong)) {
        try line(["run", String(repeating: "a", count: 100), String(repeating: "b", count: 100), "--target", "dev"])
    }
    #expect(throws: Never.self) { try line(["run", String(repeating: "a", count: 200), "--target", "dev"]) }
}

// MARK: - The text for the owner's assistants

private let toolPath = "/Applications/DontBurn.app/Contents/Helpers/dontburn-hook"

@Test func `the dev text tells the assistant both commands with --target dev`() throws {
    let instruction = try #require(OutsideCommandInstruction(
        toolPath: toolPath, target: .dev, appName: "Don't Burn Your Brain Dev",
    ))

    #expect(instruction.text == """
    Don't Burn Your Brain Dev keeps the user's time blocks and breaks. When the user asks you to start, \
    change or end one, run one command:
    '\(toolPath)' run "<command>" --target dev
    <command> is the app's short form:
    - a block: a workspace's name, then a length, such as "acme 2h", "globex 45m" or "acme 1h30"; \
    an issue key may follow the length, such as "acme 2h ACM-412"
    - a break: "break 15" for 15 minutes, or "break" for the one that is due; during a break, "break" ends it
    - "+15" adds 15 minutes, and "pause", "resume" and "end" act on the running block
    To see what is running: '\(toolPath)' status --target dev
    Run a command only when the user asks for it, one at a time. Each prints what the app did, \
    or why it refused. When it refuses, tell the user why, and never retry with a guess.
    """)
}

@Test func `the release text for commands names no target, so they reach the daily copy`() throws {
    let instruction = try #require(OutsideCommandInstruction(
        toolPath: toolPath, target: .release, appName: "Don't Burn Your Brain",
    ))

    #expect(instruction.text.hasPrefix("Don't Burn Your Brain keeps the user's time blocks and breaks."))
    #expect(instruction.text.contains("'\(toolPath)' run \"<command>\"\n"))
    #expect(instruction.text.contains("To see what is running: '\(toolPath)' status\n"))
    #expect(!instruction.text.contains("--target"))
}

@Test func `the tool's path is quoted for the shell as the hook command quotes it`() throws {
    let path = "/Volumes/Acme Tools/it's/dontburn-hook"
    let instruction = try #require(OutsideCommandInstruction(toolPath: path, target: .dev, appName: "Acme"))
    let quoted = try HookCommand(toolPath: path, target: .dev).quotedPath

    #expect(quoted == #"'/Volumes/Acme Tools/it'\''s/dontburn-hook'"#)
    #expect(instruction.text.contains("\(quoted) run \"<command>\" --target dev"))
    #expect(instruction.text.contains("\(quoted) status --target dev"))
}

@Test(arguments: [
    "dontburn-hook",
    "",
    "/opt/acme\ntools/dontburn-hook",
    "/private/var/folders/xy/AppTranslocation/0A1B/d/DontBurn.app/Contents/Helpers/dontburn-hook",
])
func `a tool path that cannot go into a command gives no text`(path: String) {
    #expect(OutsideCommandInstruction(toolPath: path, target: .dev, appName: "Don't Burn Your Brain Dev") == nil)
    #expect(OutsideCommandInstruction(toolPath: path, target: .release, appName: "Don't Burn Your Brain") == nil)
}

// MARK: - Where each target's request goes

@Test func `each target's request goes to the socket of its own build, never the other's`() throws {
    let info: [String: Any] = [
        "DontBurnReleaseBundleIdentifier": "com.example.dontburn",
        "DontBurnDevBundleIdentifier": "com.example.dontburn.dev",
    ]
    let support = URL(filePath: "/tmp/Application Support", directoryHint: .isDirectory)
    func socket(_ arguments: [String], _ environment: [String: String] = [:]) throws -> String {
        let identifier = try #require(line(arguments, environment).target.bundleIdentifier(in: info))
        return HookChannel.url(bundleIdentifier: identifier, applicationSupport: support).path(percentEncoded: false)
    }
    let dev = "/tmp/Application Support/com.example.dontburn.dev/Hook.socket"
    let release = "/tmp/Application Support/com.example.dontburn/Hook.socket"

    #expect(try socket(["run", "acme 2h", "--target", "dev"]) == dev)
    #expect(try socket(["status", "--target", "dev"]) == dev)
    #expect(try socket(["status"], ["DONTBURN_TARGET": "dev"]) == dev)
    #expect(try socket(["run", "acme 2h", "--target", "release"], ["DONTBURN_TARGET": "dev"]) == release)
    #expect(try socket(["status"]) == release)
}

// MARK: - The channel with the sample data

@Test(arguments: [nil, "", "YES", "NO", "0", "anything"] as [String?])
func `without the sample data the channel always opens`(raw: String?) {
    #expect(OutsideCommandsStandIn.opensChannel(sampleData: false, outsideCommands: raw))
}

@Test(arguments: ["YES", "yes", "Yes", "yEs", "true", "TRUE", "True", "1"])
func `with the sample data the channel opens when the launch argument says YES, true or 1 in any case`(raw: String) {
    #expect(OutsideCommandsStandIn.opensChannel(sampleData: true, outsideCommands: raw))
}

@Test(arguments: [nil, "", "NO", "no", "0", "false", "2", "on", " YES", "YES ", "YESS", "truely", "１"] as [String?])
func `with the sample data the channel stays closed without the launch argument or with any other value`(
    raw: String?,
) {
    #expect(!OutsideCommandsStandIn.opensChannel(sampleData: true, outsideCommands: raw))
}
