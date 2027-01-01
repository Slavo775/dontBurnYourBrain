import DontBurnCore
import Foundation
import SwiftData
import Testing

/// Card #259: the hook channel is open only while a hook can send to it or
/// commands from outside are on. Everything lives in a temporary folder: a
/// home with one profile, a stand-in hook tool, and the app's own folder. The
/// channel is a fake, and the defaults live in memory.
@MainActor
struct HookChannelTests {
    /// What lives as long as the app does there, and as long as the test here.
    private final class Kept {
        var objects: [AnyObject] = []
    }

    private let kept = Kept()
    private let folder: URL
    private let channel = FakeChannel()
    private let defaults = MemoryDefaults()
    private let commands = OutsideCommands(countdown: Countdown(container: nil, fixedTime: Sample.start), defaults: nil)

    init() throws {
        // The real path, as the installer resolves it: the temporary folder lies behind a link.
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: "DontBurnTests-\(UUID().uuidString)")
        for name in ["home/.claude-acme", "app", "support"] {
            try FileManager.default.createDirectory(
                at: folder.appending(path: name), withIntermediateDirectories: true,
            )
        }
        try Data("{\n  \"model\": \"opus\"\n}\n".utf8).write(to: settingsFile)
        let isMade = FileManager.default.createFile(
            atPath: path("app/dontburn-hook"), contents: Data("#!/bin/sh\n".utf8),
            attributes: [.posixPermissions: 0o755],
        )
        try #require(isMade)
    }

    private func path(_ name: String) -> String {
        folder.appending(path: name).path(percentEncoded: false)
    }

    private var settingsFile: URL {
        folder.appending(path: "home/.claude-acme/settings.json")
    }

    private func remove() {
        // A folder of this test's own, so a failure to remove it only leaves it for the system to clear.
        try? FileManager.default.removeItem(at: folder)
    }

    /// The setup of a launch, which reads no profile until ``HookSetup/refresh()``.
    private func setup(isDev: Bool = false, standIn: String? = nil, hadSessions: Bool = false) throws -> HookSetup {
        let home = isDev ? standIn : path("home")
        let command = try HookCommand(toolPath: path("app/dontburn-hook"), target: isDev ? .dev : .release)
        let setup = HookSetup(
            isDev: isDev, home: home, allowedFolder: home,
            installer: .success(HookInstaller(
                command: command, directory: folder.appending(path: "support"), allowedFolder: home,
            )),
            defaults: defaults, hadSessions: hadSessions,
        )
        kept.objects.append(setup)
        return setup
    }

    /// The sessions of a launch, listening on `receiver`, the test's channel
    /// without one, while `setup` or the commands need it.
    @discardableResult
    private func monitor(following setup: HookSetup, on receiver: FakeChannel? = nil) -> SessionMonitor {
        let monitor = SessionMonitor(
            directory: folder.appending(path: "support"), receiver: receiver ?? channel, defaults: defaults,
            now: Sample.start,
        )
        kept.objects.append(monitor)
        monitor.listen(whileNeededBy: setup, or: commands)
        return monitor
    }

    private func install(with setup: HookSetup) throws -> ClaudeProfile {
        setup.refresh()
        let profile = try #require(setup.profiles.first)
        #expect(try setup.install(setup.plan(for: profile).get()) == nil)
        return profile
    }

    private func startSession() throws {
        try channel.send(JSONSerialization.data(withJSONObject: [
            "hook_event_name": "SessionStart", "session_id": Sample.acme, "cwd": "/code/acme-web",
            "source": "startup", "claude_pid": getpid(),
        ]))
    }

    @Test func `with no hook and the switch off the channel stays closed, and no profile is read for it`() throws {
        defer { remove() }
        let setup = try setup()

        let monitor = monitor(following: setup)

        #expect(!channel.isOpen)
        #expect(channel.openings == 0)
        #expect(setup.profiles.isEmpty)
        #expect(monitor.currentSessions().isEmpty)
        setup.refresh()
        #expect(setup.statuses.values.map(\.isFound) == [false])
        #expect(channel.openings == 0)
    }

    @Test func `the switch opens the channel and closes it again`() throws {
        defer { remove() }
        let monitor = try monitor(following: setup())

        commands.isOn = true
        #expect(channel.isOpen)
        #expect(monitor.isListening)
        commands.isOn = false
        #expect(!channel.isOpen)
        #expect(!monitor.isListening)
    }

    @Test func `an install opens the channel, and the uninstall closes it`() throws {
        defer { remove() }
        let setup = try setup()
        let monitor = monitor(following: setup)

        let profile = try install(with: setup)
        #expect(channel.isOpen)
        try startSession()
        #expect(monitor.currentSessions().map(\.id) == [Sample.acme])

        #expect(try setup.uninstall(profile).get().isIdentical)
        #expect(!channel.isOpen)
        #expect(monitor.currentSessions().isEmpty)
        // One that was on its way when the channel closed is late.
        try startSession()
        #expect(monitor.currentSessions().isEmpty)
    }

    @Test func `an install on record opens the channel at the next launch before any profile is read`() throws {
        defer { remove() }
        _ = try install(with: setup())
        let next = try setup()

        monitor(following: next)

        #expect(channel.isOpen)
        #expect(next.profiles.isEmpty)
    }

    @Test func `sessions that still run are back once the channel opens again`() throws {
        defer { remove() }
        commands.isOn = true
        let monitor = try monitor(following: setup())
        try startSession()

        commands.isOn = false
        #expect(monitor.currentSessions().isEmpty)
        commands.isOn = true

        #expect(channel.openings == 2)
        #expect(monitor.currentSessions().map(\.id) == [Sample.acme])
    }

    @Test func `a hook added by hand opens the channel once the app looks, and at each launch from then on`() throws {
        defer { remove() }
        let first = try setup()
        let hooked = try install(with: first)
        let settings = try Data(contentsOf: settingsFile)
        #expect(try first.uninstall(hooked).get().isIdentical)
        let setup = try setup()
        monitor(following: setup)
        #expect(!channel.isOpen)

        // The same lines, put there by hand, so no install is on record.
        try settings.write(to: settingsFile)
        setup.refresh()
        #expect(setup.statuses.values.contains(.foundWithoutRecord))
        #expect(channel.isOpen)

        let next = FakeChannel()
        try monitor(following: self.setup(), on: next)
        #expect(next.isOpen)
    }

    @Test func `sessions of an earlier version keep the channel open until the app has looked once`() throws {
        defer { remove() }
        let setup = try setup(hadSessions: true)
        monitor(following: setup)
        #expect(channel.isOpen)

        setup.refresh()

        #expect(!channel.isOpen)
        #expect(try !self.setup(hadSessions: true).mayHaveHook)
    }

    @Test func `a Dev build that looks into no folder listens, since a scratch project can have the hook`() throws {
        defer { remove() }
        try monitor(following: setup(isDev: true))
        #expect(channel.isOpen)

        #expect(try !setup(isDev: true, standIn: path("home")).mayHaveHook)
    }
}
