@testable import DontBurnCore
import Foundation
import Testing

/// The two events an older version did not handle yet.
private let newestEvents = ["PostToolUse", "PostToolUseFailure"]

/// Makes the install on record for `desk` look as another version of the app
/// left it: `change` edits the file's `hooks`, and `created` the events the
/// record says the install created.
private func reshape(
    _ desk: HookDesk,
    file: String,
    hooks change: (inout [JSONMember]) -> Void,
    created: (inout [String]) -> Void,
) throws {
    let data = try desk.read(file)
    let newline = data.last == UInt8(ascii: "\n") ? "\n" : ""
    // Only a file this version writes back byte for byte can be reshaped that way.
    try #require(try Data((JSONValue(parsing: data).formatted + newline).utf8) == data)
    var members = try #require(JSONValue(parsing: data).members)
    var hooks = try #require(members["hooks"]?.members)
    change(&hooks)
    members["hooks"] = .object(hooks)
    try Data((JSONValue.object(members).formatted + newline).utf8).write(to: URL(filePath: file))
    let found = try onlyRecord(desk)
    var record = found.record
    created(&record.createdEvents)
    try JSONEncoder().encode(record).write(to: desk.folder.url.appending(path: "support/HookInstalls/\(found.name)"))
}

// MARK: - Another version's install

@Test(arguments: SettingsSample.installable)
func `a stale install by a version with fewer events installs again as a fresh one and uninstalls byte for byte`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        try reshape(desk, file: file) { hooks in
            hooks.removeAll { newestEvents.contains($0.key) }
        } created: { $0.removeAll { newestEvents.contains($0) } }
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))
        let fresh = try HookSettings.installing(command: moved.command.text, marker: "dontburn-hook", into: original)
        let record = try onlyRecord(desk).record

        #expect(try desk.read(file) == fresh.data)
        #expect(Set(record.createdEvents) == Set(fresh.createdEvents))
        #expect(record.createdEvents.count == fresh.createdEvents.count)
        #expect(record.createdHooks == fresh.createdHooks)
        #expect(record.wasEmpty == fresh.wasEmpty)
        let result = try moved.uninstall(settingsFile: file)
        let left = try desk.read(file)

        #expect(result.isIdentical, "differing keys: \(result.differingKeys)")
        #expect(result.differingKeys.isEmpty)
        #expect(left == original, "left behind: \(SettingsSample.text(left))")
        #expect(desk.records.isEmpty)
    }
}

@Test(arguments: SettingsSample.installable)
func `a stale install by a version with more events installs again without that event and uninstalls byte for byte`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        try reshape(desk, file: file) { hooks in
            hooks["FutureEvent"] = .array([HookSettings.group(command: desk.command)])
        } created: { $0.append("FutureEvent") }
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))
        let fresh = try HookSettings.installing(command: moved.command.text, marker: "dontburn-hook", into: original)

        #expect(try desk.read(file) == fresh.data)
        #expect(try !HookSettings.commands(in: desk.read(file)).contains(desk.command))
        #expect(try onlyRecord(desk).record.createdEvents.contains("FutureEvent"))
        let result = try moved.uninstall(settingsFile: file)

        #expect(result.isIdentical, "differing keys: \(result.differingKeys)")
        #expect(try desk.read(file) == original)
        #expect(desk.records.isEmpty)
    }
}

@Test func `uninstall takes an install's group and its list out of an event this version does not handle`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        try reshape(desk, file: file) { hooks in
            hooks["FutureEvent"] = .array([HookSettings.group(command: desk.command)])
        } created: { $0.append("FutureEvent") }

        let result = try desk.installer.uninstall(settingsFile: file)

        #expect(result.isIdentical)
        #expect(!result.wasReplaced)
        #expect(try desk.read(file) == SettingsSample.otherHook)
        #expect(desk.records.isEmpty)
    }
}

@Test func `a stale install with a group in a list it did not create is refused and left as it was`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let original = SettingsSample.lines("{", "  \"hooks\": {", "    \"FutureEvent\": []", "  }", "}")
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        // A newer version that handled FutureEvent wrote to the list the file already had.
        try reshape(desk, file: file) { hooks in
            hooks["FutureEvent"] = .array([HookSettings.group(command: desk.command)])
        } created: { _ in }
        let installed = try desk.read(file)
        let record = try onlyRecord(desk)
        let records = desk.records
        let moved = try movedCopy(of: desk)

        #expect(moved.status(ofSettingsFile: file) == .stale)
        #expect(throws: HookInstallError.alreadyInstalled) { try moved.plan(forSettingsFile: file) }

        #expect(try desk.read(file) == installed)
        #expect(desk.records == records)
        #expect(try onlyRecord(desk).record == record.record)
        #expect(try desk.files(in: ".claude-acme") == ["settings.json"])
    }
}

@Test func `uninstalling such a stale install takes out what it can and leaves the rest to remove by hand`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let original = SettingsSample.lines("{", "  \"hooks\": {", "    \"FutureEvent\": []", "  }", "}")
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        try reshape(desk, file: file) { hooks in
            hooks["FutureEvent"] = .array([HookSettings.group(command: desk.command)])
        } created: { _ in }
        let moved = try movedCopy(of: desk)

        let result = try moved.uninstall(settingsFile: file)
        let left = try desk.read(file)

        // It took the handled events' groups out, so the sheet still says the hook is removed.
        #expect(!result.removedNothing)
        #expect(!result.isIdentical)
        #expect(result.keptBackup != nil)
        #expect(HookSettings.commands(in: left) == [desk.command])
        #expect(try JSONValue(parsing: left).members?["hooks"]?.members?.map(\.key) == ["FutureEvent"])
        #expect(moved.status(ofSettingsFile: file) == .foundWithoutRecord)
    }
}

@Test func `uninstall takes only the recorded command's own groups out of a list the install created`() throws {
    let command = "'/Applications/DontBurn.app/Contents/Helpers/dontburn-hook'"
    let own = HookSettings.group(command: command)
    let ownHook = try #require(own.members?["hooks"]?.values?.first)
    let notify = JSONValue.object([
        JSONMember("type", .string("command")), JSONMember("command", .string("~/bin/acme-notify")),
    ])
    let other = JSONValue.object([JSONMember("hooks", .array([notify]))])
    let mixed = JSONValue.object([JSONMember("hooks", .array([ownHook, notify]))])
    let moved = HookSettings.group(command: "'/Volumes/Globex/DontBurn.app/Contents/Helpers/dontburn-hook'")
    let edit = try HookSettings.installing(command: command, marker: "dontburn-hook", into: SettingsSample.emptyObject)
    var members = try #require(JSONValue(parsing: edit.data).members)
    var hooks = try #require(members["hooks"]?.members)
    hooks["FutureEvent"] = .array([own, other, mixed, moved])
    hooks["LaterEvent"] = .array([own])
    members["hooks"] = .object(hooks)
    let installed = Data((JSONValue.object(members).formatted + "\n").utf8)

    let after = try HookSettings.uninstalling(
        command: command,
        createdHooks: edit.createdHooks,
        createdEvents: edit.createdEvents + ["FutureEvent"],
        wasEmpty: edit.wasEmpty,
        from: installed,
    )
    let left = try #require(JSONValue(parsing: after).members?["hooks"]?.members)

    // Another group, a group with another hook beside the app's, and another
    // copy's group stay, and so does a list the install did not create.
    #expect(left.map(\.key) == ["FutureEvent", "LaterEvent"])
    #expect(left["FutureEvent"] == .array([other, mixed, moved]))
    #expect(left["LaterEvent"] == .array([own]))
}
