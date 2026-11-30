@testable import DontBurnCore
import Foundation
import Testing

/// The events card #53 added, which an install by an older version lacks.
private let newerEvents = ["PostToolUse", "PostToolUseFailure"]

/// `data`, written by this version's install, as an older version that
/// handled fewer events left it: the same text without the lists of `dropped`.
private func olderInstall(_ data: Data, dropping dropped: [String] = newerEvents) throws -> Data {
    let value = try JSONValue(parsing: data)
    let newline = data.last == UInt8(ascii: "\n") ? "\n" : ""
    // Only a file this version writes back byte for byte can be cut down that way.
    try #require(Data((value.formatted + newline).utf8) == data)
    var members = try #require(value.members)
    var hooks = try #require(members["hooks"]?.members)
    for event in dropped {
        hooks[event] = nil
    }
    members["hooks"] = .object(hooks)
    return Data((JSONValue.object(members).formatted + newline).utf8)
}

/// Makes the install on record for `desk` look as a version without the
/// events `dropped` left it.
private func makeOlder(_ desk: HookDesk, file: String, dropping dropped: [String] = newerEvents) throws {
    try olderInstall(desk.read(file), dropping: dropped).write(to: URL(filePath: file))
    let name = try #require(desk.records.first { $0.hasSuffix(".json") })
    let url = desk.folder.url.appending(path: "support/HookInstalls/\(name)")
    var record = try JSONDecoder().decode(HookInstallRecord.self, from: Data(contentsOf: url))
    record.createdEvents.removeAll { dropped.contains($0) }
    try JSONEncoder().encode(record).write(to: url)
}

// MARK: - An install by an older version

@Test(arguments: SettingsSample.installable)
func `an install on record that lacks a newer event shows as outdated, and uninstalls byte for byte`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        try makeOlder(desk, file: file)

        #expect(desk.installer.status(ofSettingsFile: file) == .outdated)
        #expect(throws: HookInstallError.alreadyInstalled) { try desk.installer.plan(forSettingsFile: file) }
        let result = try desk.installer.uninstall(settingsFile: file)

        #expect(try desk.read(file) == original)
        #expect(result.isIdentical)
        #expect(desk.records.isEmpty)
        #expect(desk.installer.status(ofSettingsFile: file) == .notInstalled)
    }
}

@Test func `installing again after the uninstall gives a current install`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        try makeOlder(desk, file: file)
        _ = try desk.installer.uninstall(settingsFile: file)

        try desk.install(file)

        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
        #expect(try !HookSettings.lacksAnEvent(command: desk.command, in: desk.read(file)))
    }
}

@Test func `a current install on record is installed, not outdated`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)

        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
    }
}

@Test(arguments: [["PostToolUseFailure"], ["SessionStart"], Array(HookEvent.handledNames.dropFirst())])
func `an install that lacks any of the events, but not all, shows as outdated`(dropped: [String]) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        // Every list is the install's own, so dropping one is what a version without it left.
        let file = try desk.profile(".claude-acme", settings: SettingsSample.emptyObject)
        try desk.install(file)
        try makeOlder(desk, file: file, dropping: dropped)

        #expect(desk.installer.status(ofSettingsFile: file) == .outdated)
        #expect(try desk.installer.uninstall(settingsFile: file).isIdentical)
        #expect(try desk.read(file) == SettingsSample.emptyObject)
    }
}

@Test(arguments: [SettingsSample.otherHook, SettingsSample.zeroBytes, SettingsSample.emptyObject])
func `an install on record whose groups were all taken out by hand shows as installed, as before`(
    byHand: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        try byHand.write(to: URL(filePath: file))

        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
    }
}

@Test func `an install on record whose file holds no JSON object shows as installed`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)

        for text in ["not json", "[]", "{\"hooks\": "] {
            try Data(text.utf8).write(to: URL(filePath: file))
            #expect(desk.installer.status(ofSettingsFile: file) == .installed, "\(text)")
        }
    }
}

@Test func `an install on record whose file cannot be read shows as installed`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        try makeOlder(desk, file: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        // Readable again, so the temporary folder can be removed.
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file) }

        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
    }
}

// MARK: - Which file lacks an event

private let command = "'/Applications/DontBurn.app/Contents/Helpers/dontburn-hook'"

/// The lines to add by hand, as an object, with the list of `event` set to `list`.
private func manual(_ event: String, _ list: JSONValue?) throws -> Data {
    var members = try #require(JSONValue(parsing: Data(HookSettings.manualLines(command: command).utf8)).members)
    var hooks = try #require(members["hooks"]?.members)
    hooks[event] = list
    members["hooks"] = .object(hooks)
    return Data(JSONValue.object(members).formatted.utf8)
}

@Test func `a file with the hook on every handled event lacks none`() {
    #expect(!HookSettings.lacksAnEvent(command: command, in: Data(HookSettings.manualLines(command: command).utf8)))
}

@Test(arguments: HookEvent.handledNames)
func `a file without the hook on any one handled event lacks one`(event: String) throws {
    let otherTool = JSONValue.object([JSONMember("hooks", .array([.object([
        JSONMember("type", .string("command")), JSONMember("command", .string("~/bin/acme-notify")),
    ])]))])
    let byHand = JSONValue.object([JSONMember("hooks", .array([.object([
        JSONMember("type", .string("command")), JSONMember("command", .string(command)),
    ]), .object([
        JSONMember("type", .string("command")), JSONMember("command", .string("~/bin/acme-notify")),
    ])]))])

    for list in [nil, .array([]), .array([otherTool]), .array([byHand])] as [JSONValue?] {
        #expect(try HookSettings.lacksAnEvent(command: command, in: manual(event, list)))
    }
}

@Test func `a file with another command's hook on every event lacks them all`() {
    let dev = Data(HookSettings.manualLines(command: command + " --target dev").utf8)

    #expect(HookSettings.lacksAnEvent(command: command, in: dev))
}

@Test(arguments: [SettingsSample.zeroBytes, SettingsSample.emptyObject, SettingsSample.emptyHooks])
func `zero bytes and an object without the hook count as lacking every event`(data: Data) {
    #expect(HookSettings.lacksAnEvent(command: command, in: data))
}

@Test(arguments: ["not json", "[]", "\"made-up\"", "{\"hooks\": ", "null"])
func `text that is not a JSON object tells nothing, so lacks nothing`(text: String) {
    #expect(!HookSettings.lacksAnEvent(command: command, in: Data(text.utf8)))
}

@Test func `the events running only the command are found in the handled order, and only those`() throws {
    #expect(HookSettings.events(runningOnly: command, in: Data(HookSettings.manualLines(command: command).utf8))
        == HookEvent.handledNames)
    #expect(try HookSettings.events(runningOnly: command, in: manual("Stop", nil))
        == HookEvent.handledNames.filter { $0 != "Stop" })
    let mixed = JSONValue.object([JSONMember("hooks", .array([
        .object([JSONMember("type", .string("command")), JSONMember("command", .string(command))]),
        .object([JSONMember("type", .string("command")), JSONMember("command", .string("~/bin/acme-notify"))]),
    ]))])
    #expect(try HookSettings.events(runningOnly: command, in: manual("Notification", .array([mixed])))?
        .contains("Notification") == false)
    #expect(HookSettings.events(runningOnly: command + " --target dev", in: Data(
        HookSettings.manualLines(command: command).utf8,
    )) == [])
}

@Test func `zero bytes run the command on no event, and text that is not a JSON object tells nothing`() {
    #expect(HookSettings.events(runningOnly: command, in: SettingsSample.zeroBytes) == [])
    #expect(HookSettings.events(runningOnly: command, in: SettingsSample.emptyHooks) == [])
    for text in ["not json", "[]", "null", "\"made-up\""] {
        #expect(HookSettings.events(runningOnly: command, in: Data(text.utf8)) == nil, "\(text)")
    }
}
