@testable import DontBurnCore
import Foundation
import Testing

// MARK: - Uninstalling a stale install

@Test(arguments: SettingsSample.installable)
func `uninstalling a stale install gives back the file from before the install`(original: Data) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: original)
        try desk.install(file)
        let moved = try movedCopy(of: desk)
        try #require(moved.status(ofSettingsFile: file) == .stale)

        let result = try moved.uninstall(settingsFile: file)

        #expect(try desk.read(file) == original)
        #expect(result.isIdentical)
        #expect(!result.removedNothing)
        #expect(!result.wasReplaced)
        #expect(result.keptBackup == nil)
        #expect(desk.records.isEmpty)
        #expect(moved.status(ofSettingsFile: file) == .notInstalled)
        #expect(desk.installer.status(ofSettingsFile: file) == .notInstalled)
    }
}

@Test func `uninstalling a stale install pointed at this copy by hand leaves the file and keeps the backup`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let moved = try movedCopy(of: desk)
        // The user swapped the old copy's path for this one's in the file.
        let installed = try SettingsSample.text(desk.read(file))
        let byHand = Data(installed.replacing(desk.tool, with: moved.command.toolPath).utf8)
        try byHand.write(to: URL(filePath: file))
        try #require(SettingsSample.hooks(running: moved.command.text, in: byHand) == HookEvent.handledNames.count)
        let inode = try desk.inode(file)

        #expect(moved.status(ofSettingsFile: file) == .stale)
        #expect(throws: HookInstallError.alreadyInstalled) { try moved.plan(forSettingsFile: file) }
        let result = try moved.uninstall(settingsFile: file)

        #expect(try desk.read(file) == byHand)
        #expect(try desk.inode(file) == inode)
        #expect(result.removedNothing)
        #expect(!result.isIdentical)
        #expect(result.differingKeys == ["hooks"])
        #expect(!result.wasReplaced)
        #expect(result.keptBackup != nil)
        #expect(desk.records.count == 1)
        #expect(desk.records.allSatisfy { $0.hasSuffix(".backup") })
        #expect(moved.status(ofSettingsFile: file) == .foundWithoutRecord)
        #expect(desk.installer.status(ofSettingsFile: file) == .foundWithoutRecord)
    }
}

// MARK: - The command on record

@Test func `the recorded command is the install's own, read by any copy, and nil without one`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let shared = try desk.profile("shared", settings: SettingsSample.otherHook)
        let acme = try desk.profile(".claude-acme", linkingTo: shared)
        let moved = try movedCopy(of: desk)

        #expect(desk.installer.recordedCommand(ofSettingsFile: shared) == nil)
        #expect(moved.recordedCommand(ofSettingsFile: shared) == nil)

        try desk.install(acme)

        for installer in [desk.installer, moved] {
            #expect(installer.recordedCommand(ofSettingsFile: shared) == desk.command)
            #expect(installer.recordedCommand(ofSettingsFile: acme) == desk.command)
        }
        // The command differs from the copy's own exactly when the install is stale.
        #expect(moved.recordedCommand(ofSettingsFile: acme) != moved.command.text)
        #expect(desk.installer.recordedCommand(ofSettingsFile: acme) == desk.installer.command.text)
        #expect(desk.installer.recordedCommand(ofSettingsFile: temporary.path("elsewhere/settings.json")) == nil)

        try moved.install(moved.plan(forSettingsFile: acme))

        #expect(desk.installer.recordedCommand(ofSettingsFile: acme) == moved.command.text)
        _ = try moved.uninstall(settingsFile: acme)
        #expect(moved.recordedCommand(ofSettingsFile: acme) == nil)
    }
}

@Test func `outside the allowed folder no command is on record, even for an install there`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let narrower = try HookInstaller(
            command: desk.installer.command,
            directory: temporary.url.appending(path: "support"),
            allowedFolder: temporary.make("home/.claude-globex"),
        )

        #expect(narrower.recordedCommand(ofSettingsFile: file) == nil)
    }
}

@Test func `the stale command is the old copy's, and nil for this copy's own install, with no record or out of reach`(
) throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        let moved = try movedCopy(of: desk)
        let narrower = try HookInstaller(
            command: moved.command,
            directory: temporary.url.appending(path: "support"),
            allowedFolder: temporary.make("home/.claude-globex"),
        )

        #expect(moved.staleCommand(ofSettingsFile: file) == nil)

        try desk.install(file)
        try #require(moved.status(ofSettingsFile: file) == .stale)
        try #require(narrower.status(ofSettingsFile: file) == .outOfReach)

        #expect(moved.staleCommand(ofSettingsFile: file) == desk.command)
        #expect(desk.installer.staleCommand(ofSettingsFile: file) == nil)
        #expect(narrower.staleCommand(ofSettingsFile: file) == nil)
        #expect(moved.staleCommand(ofSettingsFile: temporary.path("elsewhere/settings.json")) == nil)

        _ = try moved.uninstall(settingsFile: file)

        #expect(moved.staleCommand(ofSettingsFile: file) == nil)
    }
}

@Test func `the lines to take out for a stale install run the old command on every handled event`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.otherHook)
        try desk.install(file)
        let moved = try movedCopy(of: desk)
        let recorded = try #require(moved.recordedCommand(ofSettingsFile: file))

        let lines = Data(HookSettings.manualLines(command: recorded).utf8)

        #expect(SettingsSample.hooks(running: desk.command, in: lines) == HookEvent.handledNames.count)
        #expect(SettingsSample.hooks(running: moved.command.text, in: lines) == 0)
    }
}

// MARK: - A file emptied while installed

@Test func `a file emptied to zero bytes while installed comes back as zero bytes after installing again`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.emptyObject)
        try desk.install(file)
        try SettingsSample.zeroBytes.write(to: URL(filePath: file))
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))

        #expect(try onlyRecord(desk).record.wasEmpty)
        let again = try desk.read(file)
        #expect(SettingsSample.hooks(running: moved.command.text, in: again) == HookEvent.handledNames.count)
        _ = try moved.uninstall(settingsFile: file)
        #expect(try desk.read(file) == SettingsSample.zeroBytes)
        #expect(moved.status(ofSettingsFile: file) == .notInstalled)
    }
}

@Test func `a file that was zero bytes before the install keeps that through installing again`() throws {
    try withTemporaryFolder { temporary in
        let desk = try HookDesk(temporary)
        let file = try desk.profile(".claude-acme", settings: SettingsSample.zeroBytes)
        try desk.install(file)
        let moved = try movedCopy(of: desk)

        try moved.install(moved.plan(forSettingsFile: file))

        #expect(try onlyRecord(desk).record.wasEmpty)
        #expect(try moved.uninstall(settingsFile: file).isIdentical)
        #expect(try desk.read(file) == SettingsSample.zeroBytes)
    }
}
