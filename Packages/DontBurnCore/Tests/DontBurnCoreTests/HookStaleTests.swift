@testable import DontBurnCore
import Foundation
import Testing

/// The installer of a copy of the app moved to `moved`: its own tool, and
/// the same records and profiles as `desk`, as two copies with one bundle
/// identifier share them.
private func movedCopy(of desk: HookDesk, to moved: String = "moved") throws -> HookInstaller {
    let tool = try desk.folder.make(moved) + "/dontburn-hook"
    let made = FileManager.default.createFile(
        atPath: tool,
        contents: Data("#!/bin/sh\nexit 0\n".utf8),
        attributes: [.posixPermissions: 0o755],
    )
    try #require(made)
    return try HookInstaller(
        command: HookCommand(toolPath: tool, target: .release),
        directory: desk.folder.url.appending(path: "support"),
        allowedFolder: desk.folder.path("home"),
    )
}

/// The one record on file for `desk`, by its file name.
private func onlyRecord(_ desk: HookDesk) throws -> (name: String, record: HookInstallRecord) {
    let names = desk.records.filter { $0.hasSuffix(".json") }
    try #require(names.count == 1)
    let url = desk.folder.url.appending(path: "support/HookInstalls/\(names[0])")
    return try (names[0], JSONDecoder().decode(HookInstallRecord.self, from: Data(contentsOf: url)))
}

/// The backup on file for `desk`.
private func onlyBackup(_ desk: HookDesk) throws -> Data {
    let name = try #require(desk.records.first { $0.hasSuffix(".backup") })
    return try desk.read(desk.folder.path("support/HookInstalls/\(name)"))
}

/// `data` with every `old` tool path written as `new`.
private func swapping(_ old: String, for new: String, in data: Data) -> Data {
    Data(SettingsSample.text(data).replacing(old, with: new).utf8)
}

// MARK: - The status

@Test func `an install on record for another copy's command is stale, and the copy that made it sees it installed`(
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let moved = try movedCopy(of: desk)

        #expect(moved.status(ofSettingsFile: file) == .stale)
        #expect(desk.installer.status(ofSettingsFile: file) == .installed)
    }
}

@Test func `a stale install wins over an outdated one`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.emptyObject)
        try desk.install(file)
        // The file runs the old command on only some events, as an older version left it.
        let groups = try #require(JSONValue(parsing: desk.read(file)).members?["hooks"]?.members)
        var members = try #require(JSONValue(parsing: desk.read(file)).members)
        members["hooks"] = .object(groups.filter { $0.key != "PostToolUse" })
        try Data((JSONValue.object(members).formatted + "\n").utf8).write(to: URL(filePath: file))
        let moved = try movedCopy(of: desk)

        #expect(desk.installer.status(ofSettingsFile: file) == .outdated)
        #expect(moved.status(ofSettingsFile: file) == .stale)
    }
}

@Test func `without an install on record another copy sees what it saw before`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let empty = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        let byHand = try desk.profile(
            ".claude-globex", settings: Data((HookSettings.manualLines(command: desk.command) + "\n").utf8),
        )
        let moved = try movedCopy(of: desk)

        #expect(moved.status(ofSettingsFile: empty) == .notInstalled)
        // The tool's name is the same in every copy, so a hook added by hand is found.
        #expect(moved.status(ofSettingsFile: byHand) == .foundWithoutRecord)
        #expect(moved.status(ofSettingsFile: temporary.path("elsewhere/settings.json")) == .outOfReach)
        #expect(desk.records.isEmpty)
    }
}

// MARK: - Installing again

@Test(arguments: SettingsSample.installable)
func `installing again gives a fresh install of this copy, which differs from the old one only in the path`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        let old = try desk.read(file)
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))

        let fresh = try HookSettings.installing(command: moved.command.text, marker: "dontburn-hook", into: original)
        #expect(try desk.read(file) == fresh.data)
        #expect(try desk.read(file) == swapping(desk.tool, for: moved.command.toolPath, in: old))
        #expect(moved.status(ofSettingsFile: file) == .installed)
        #expect(desk.installer.status(ofSettingsFile: file) == .stale)
        #expect(try desk.files(in: ".claude-acme") == ["settings.json"])
    }
}

@Test(arguments: SettingsSample.installable)
func `the plan to install again takes out each old line and adds it back with this copy's path`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        let old = try desk.read(file)
        let moved = try movedCopy(of: desk)

        let plan = try moved.plan(forSettingsFile: file)
        let removed = plan.changedLines.filter { $0.kind == .removed }
        let added = plan.changedLines.filter { $0.kind == .added }

        #expect(plan.original == old)
        #expect(try desk.read(file) == old)
        #expect(removed.count == HookEvent.handledNames.count)
        #expect(removed.map(\.number) == added.map(\.number))
        #expect(removed.allSatisfy { $0.text.contains(desk.tool) })
        #expect(removed.map { $0.text.replacing(desk.tool, with: moved.command.toolPath) } == added.map(\.text))
    }
}

@Test func `installing again keeps the record's id and backup, with the new command and inode`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let before = try onlyRecord(desk)
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))
        let after = try onlyRecord(desk)

        #expect(desk.records.count == 2)
        #expect(after.name == before.name)
        #expect(try onlyBackup(desk) == SettingsSample.otherHook)
        #expect(after.record.command == moved.command.text)
        #expect(try after.record.inode == desk.inode(file))
        #expect(after.record.inode != before.record.inode)
        #expect(after.record.settingsFile == before.record.settingsFile)
        #expect(after.record.createdHooks == before.record.createdHooks)
        #expect(after.record.createdEvents == before.record.createdEvents)
        #expect(after.record.wasEmpty == before.record.wasEmpty)
        let record = temporary.path("support/HookInstalls/\(after.name)")
        #expect(try FileManager.default.attributesOfItem(atPath: record)[.posixPermissions] as? Int == 0o600)
    }
}

@Test(arguments: SettingsSample.installable)
func `installing again, then uninstalling, gives back the file from before the first install`(
    original: Data,
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        let moved = try movedCopy(of: desk)
        try moved.install(moved.plan(forSettingsFile: file))

        let result = try moved.uninstall(settingsFile: file)

        #expect(try desk.read(file) == original)
        #expect(result.isIdentical)
        #expect(!result.wasReplaced)
        #expect(desk.records.isEmpty)
        #expect(moved.status(ofSettingsFile: file) == .notInstalled)
    }
}

@Test func `a copy moved back installs again over the other one and still uninstalls byte for byte`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherEvent)
        try desk.install(file)
        let installed = try desk.read(file)
        let moved = try movedCopy(of: desk)
        try moved.install(moved.plan(forSettingsFile: file))

        #expect(desk.installer.status(ofSettingsFile: file) == .stale)
        try desk.install(file)

        #expect(try desk.read(file) == installed)
        #expect(moved.status(ofSettingsFile: file) == .stale)
        #expect(try desk.installer.uninstall(settingsFile: file).isIdentical)
        #expect(try desk.read(file) == SettingsSample.otherEvent)
    }
}

// MARK: - Refusals while installing again

@Test func `a file changed after the plan to install again was shown is not written, nor is the record`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let record = try onlyRecord(desk)
        let records = desk.records
        let moved = try movedCopy(of: desk)
        let plan = try moved.plan(forSettingsFile: file)
        let changed = try SettingsSample.setting("model", to: .string("sonnet"), in: desk.read(file))
        try changed.write(to: URL(filePath: file))

        #expect(throws: HookInstallError.changedMeanwhile) { try moved.install(plan) }

        #expect(try desk.read(file) == changed)
        #expect(desk.records == records)
        #expect(try onlyRecord(desk).record == record.record)
        #expect(try desk.files(in: ".claude-acme") == ["settings.json"])
        #expect(moved.status(ofSettingsFile: file) == .stale)
    }
}

@Test func `an install again whose new file cannot be written leaves the file, the record and no temporary file`(
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let installed = try desk.read(file)
        let record = try onlyRecord(desk)
        let records = desk.records
        let moved = try movedCopy(of: desk)
        let plan = try moved.plan(forSettingsFile: file)
        let folder = temporary.path("home/.claude-acme")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        // Writable again, so the temporary folder can be removed.
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        #expect(throws: HookInstallError.writeFailed) { try moved.install(plan) }

        #expect(try desk.read(file) == installed)
        #expect(desk.records == records)
        #expect(try onlyRecord(desk).record == record.record)
        #expect(try desk.files(in: ".claude-acme") == ["settings.json"])
    }
}

@Test func `an install again whose record cannot be staged leaves the file and the record as they were`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let installed = try desk.read(file)
        let record = try onlyRecord(desk)
        let records = desk.records
        let moved = try movedCopy(of: desk)
        let plan = try moved.plan(forSettingsFile: file)
        let folder = temporary.path("support/HookInstalls")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        // Writable again, so the temporary folder can be removed.
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        #expect(throws: HookInstallError.writeFailed) { try moved.install(plan) }

        #expect(try desk.read(file) == installed)
        #expect(desk.records == records)
        #expect(try onlyRecord(desk).record == record.record)
        #expect(try desk.files(in: ".claude-acme") == ["settings.json"])
        #expect(moved.status(ofSettingsFile: file) == .stale)
    }
}

@Test func `a plan from before this copy's own install is refused, as installing twice is`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let moved = try movedCopy(of: desk)
        let plan = try moved.plan(forSettingsFile: file)
        try moved.install(plan)
        let again = try desk.read(file)

        #expect(throws: HookInstallError.alreadyInstalled) { try moved.plan(forSettingsFile: file) }
        #expect(throws: HookInstallError.alreadyInstalled) { try moved.install(plan) }
        #expect(try desk.read(file) == again)
    }
}

@Test func `without this copy's tool a stale install is not planned or installed again`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let installed = try desk.read(file)
        let moved = try movedCopy(of: desk)
        let plan = try moved.plan(forSettingsFile: file)
        try FileManager.default.removeItem(atPath: moved.command.toolPath)

        #expect(throws: HookInstallError.toolMissing) { try moved.plan(forSettingsFile: file) }
        #expect(throws: HookInstallError.toolMissing) { try moved.install(plan) }
        #expect(try desk.read(file) == installed)
    }
}

// MARK: - A translocated copy

@Test(arguments: [
    "/private/var/folders/ab/cd/T/AppTranslocation/0F6E2B6C-5A1D-4C33-9E59-3B1C2D4E5F60/d/DontBurn.app"
        + "/Contents/Helpers/dontburn-hook",
    "/var/folders/ab/cd/T/AppTranslocation/x/d/Acme Tools/DontBurn.app/Contents/Helpers/dontburn-hook",
    "/AppTranslocation/dontburn-hook",
])
func `a tool path through a folder named AppTranslocation is translocated`(path: String) {
    #expect(throws: HookInstallError.translocated) { try HookCommand(toolPath: path, target: .release) }
    #expect(throws: HookInstallError.translocated) { try HookCommand(toolPath: path, target: .dev) }
}

@Test(arguments: [
    "/Applications/AppTranslocationX/DontBurn.app/Contents/Helpers/dontburn-hook",
    "/Applications/MyAppTranslocation/DontBurn.app/Contents/Helpers/dontburn-hook",
    "/Volumes/Acme/AppTranslocation.app/Contents/Helpers/dontburn-hook",
    "/opt/apptranslocation/dontburn-hook",
])
func `a tool path that only names AppTranslocation in part is accepted`(path: String) throws {
    #expect(try HookCommand(toolPath: path, target: .release).toolPath == path)
}

@Test func `a relative path through AppTranslocation is refused as unsafe first`() {
    #expect(throws: HookInstallError.unsafeToolPath) {
        try HookCommand(toolPath: "AppTranslocation/dontburn-hook", target: .release)
    }
}
