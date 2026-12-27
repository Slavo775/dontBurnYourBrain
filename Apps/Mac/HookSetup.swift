import DontBurnCore
import Foundation
import Observation
import os

/// The Claude Code profiles on this Mac and whether each has the hook, for
/// the Sessions tab and for the expanded panel with no session to show.
///
/// The Release build looks for profiles in the home folder and may install
/// into any of them. The Dev build never looks at the real home folder: it
/// looks only in the stand-in folder its launch argument names, installs only
/// into settings files inside it, and offers the lines for a scratch project
/// for every other profile. Nothing is read until ``refresh()``.
@MainActor
@Observable
final class HookSetup {
    /// The defaults key of the profile folders added by hand. The defaults
    /// belong to this Mac and are never synced.
    static let addedFoldersKey = "ClaudeProfileFolders"
    /// The defaults key of what the last look found, see ``mayHaveHook``.
    static let foundHookKey = "hook.found"

    /// Whether this is the Dev build.
    let isDev: Bool
    /// The installer, or `nil` when no hook can be written, as ``installerError`` says.
    let installer: HookInstaller?
    /// Why there is no installer, or `nil` when there is one.
    let installerError: HookInstallError?
    /// The profiles found and added, as of the last ``refresh()``.
    private(set) var profiles: [ClaudeProfile] = []
    /// Each profile's hook, as of the last ``refresh()``. Empty without an installer.
    private(set) var statuses: [ClaudeProfile.ID: HookStatus] = [:]

    /// Where profiles are looked for, or `nil` for nowhere.
    private let home: String?
    /// The folder settings files may be read and written in, as
    /// ``HookInstaller/init(command:directory:allowedFolder:)`` takes it.
    private let allowedFolder: String?
    private let defaults: UserDefaults
    /// Whether the last look, of this launch or an earlier one, found a hook in a profile.
    private var foundHook: Bool
    /// Called after each look at the profiles, when ``mayHaveHook`` may have changed.
    @ObservationIgnored var onLook: (() -> Void)?
    /// Whether the profiles are a fixed sample, which ``refresh()`` keeps.
    private var isSample = false
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "hook")

    /// With `hadSessions`, sessions were saved before, so until the first look a hook counts as found.
    init(
        isDev: Bool,
        home: String?,
        allowedFolder: String?,
        installer: Result<HookInstaller, HookInstallError>,
        defaults: UserDefaults,
        hadSessions: Bool = false,
    ) {
        self.isDev = isDev
        self.home = home
        self.allowedFolder = allowedFolder
        self.defaults = defaults
        foundHook = defaults.object(forKey: Self.foundHookKey) as? Bool ?? hadSessions
        switch installer {
        case let .success(installer):
            self.installer = installer
            installerError = nil
        case let .failure(error):
            self.installer = nil
            installerError = error
        }
    }

    /// The setup of this build, with `standIn` from the Dev build's
    /// `-DontBurnStandInHome` launch argument.
    static func current(standIn: String?) -> HookSetup {
        let isDev = BuildInfo.isDevBuild
        let reach = ProfileReach(
            isDev: isDev,
            standIn: standIn,
            home: FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false),
        )
        // The app's own folder, or none without a bundle identifier.
        let directory = Bundle.main.bundleIdentifier.map {
            StoreLocation.directory(bundleIdentifier: $0, applicationSupport: .applicationSupportDirectory)
        }
        return HookSetup(
            isDev: isDev,
            home: reach.home,
            allowedFolder: reach.allowedFolder,
            installer: makeInstaller(in: directory, isDev: isDev, allowedFolder: reach.allowedFolder),
            defaults: .standard,
            hadSessions: directory.map(SessionStore.isSaved(in:)) == true,
        )
    }

    private static func makeInstaller(
        in directory: URL?, isDev: Bool, allowedFolder: String?,
    ) -> Result<HookInstaller, HookInstallError> {
        let tool = Bundle.main.bundleURL.appending(path: "Contents/Helpers/dontburn-hook").path(percentEncoded: false)
        guard let directory, FileManager.default.isExecutableFile(atPath: tool) else { return .failure(.toolMissing) }
        do {
            let command = try HookCommand(toolPath: tool, target: isDev ? .dev : .release)
            return .success(HookInstaller(command: command, directory: directory, allowedFolder: allowedFolder))
        } catch {
            return .failure(error as? HookInstallError ?? .unsafeToolPath)
        }
    }

    /// The lines to add or take out by hand, or `nil` without an installer.
    var manualLines: String? {
        installer.map { HookSettings.manualLines(command: $0.command.text) }
    }

    /// The lines for a scratch project, in the Dev build when it has no
    /// stand-in folder or a profile lies outside it, otherwise `nil`.
    var scratchLines: String? {
        guard isDev, allowedFolder == nil || statuses.values.contains(.outOfReach) else { return nil }
        return manualLines
    }

    /// What tells an agent to report its issue with this copy's hook tool,
    /// while a profile's row reads hook installed and is neither outdated nor
    /// stale, otherwise `nil`. Without an installer, as for a translocated
    /// copy or a missing tool, it is `nil` too.
    var issueInstruction: IssueInstruction? {
        guard let installer,
              statuses.values.contains(where: { $0 == .installed || $0 == .foundWithoutRecord })
        else { return nil }
        return IssueInstruction(
            toolPath: installer.command.toolPath, target: isDev ? .dev : .release, appName: Bundle.main.displayName,
        )
    }

    /// What tells the owner's assistants to start blocks and breaks with
    /// this copy's hook tool, in the Dev build with `--target dev`, or `nil`
    /// without an installer, as for a translocated copy or a missing tool.
    var commandInstruction: OutsideCommandInstruction? {
        installer.flatMap {
            OutsideCommandInstruction(
                toolPath: $0.command.toolPath, target: isDev ? .dev : .release, appName: Bundle.main.displayName,
            )
        }
    }

    /// The folder the profile folder picker opens in: `nil`, the system's
    /// default, in the Release build. The Dev build opens it in its stand-in
    /// folder, or in the temporary folder without one, so it never shows the
    /// real home folder, which the system may have remembered.
    var pickerFolder: URL? {
        guard isDev else { return nil }
        return allowedFolder.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? FileManager.default.temporaryDirectory
    }

    /// Whether a hook can be sending events, so the hook channel has to be
    /// open. Reads no profile, so it can be asked at launch: an install is on
    /// record, or the last look found a hook.
    ///
    /// A copy that cannot tell says yes: one without an installer, and a Dev
    /// build while it offers ``scratchLines``, because the hook can be in a
    /// scratch project it never looks into.
    var mayHaveHook: Bool {
        guard let installer, scratchLines == nil else { return true }
        return installer.hasInstall || foundHook
    }

    /// Looks for the profiles again, and reads each one's hook.
    func refresh() {
        guard !isSample else { return }
        let added = defaults.stringArray(forKey: Self.addedFoldersKey) ?? []
        profiles = ClaudeProfile.find(inHome: home, added: added, allowedFolder: allowedFolder)
        guard let installer else {
            statuses = [:]
            return
        }
        statuses = Dictionary(uniqueKeysWithValues: profiles.map { profile in
            (profile.id, profile.settingsFile.map(installer.status(ofSettingsFile:)) ?? .outOfReach)
        })
        foundHook = statuses.values.contains(where: \.isFound)
        defaults.set(foundHook, forKey: Self.foundHookKey)
        onLook?()
    }

    /// Each profile's hook, read again.
    func currentStatuses() -> [HookStatus] {
        refresh()
        return Array(statuses.values)
    }

    /// Adds the profile folders at `urls`, kept in this Mac's defaults.
    func add(_ urls: [URL]) {
        var added = defaults.stringArray(forKey: Self.addedFoldersKey) ?? []
        for path in urls.map({ $0.path(percentEncoded: false) }) where !added.contains(path) {
            added.append(path)
        }
        defaults.set(added, forKey: Self.addedFoldersKey)
        refresh()
    }

    /// The other profiles that share `profile`'s settings file.
    func sharers(of profile: ClaudeProfile) -> [ClaudeProfile] {
        profile.sharers(among: profiles)
    }

    /// The install into `profile`'s settings file, for the user to confirm.
    func plan(for profile: ClaudeProfile) -> Result<HookInstallPlan, HookInstallError> {
        guard let installer else { return .failure(installerError ?? .toolMissing) }
        guard let file = profile.settingsFile else { return .failure(.outsideAllowedFolder) }
        do {
            return try .success(installer.plan(forSettingsFile: file))
        } catch {
            return .failure(logged(error, action: "plan an install"))
        }
    }

    /// Writes `plan`, which the user confirmed.
    func install(_ plan: HookInstallPlan) -> HookInstallError? {
        defer { refresh() }
        guard let installer else { return installerError ?? .toolMissing }
        do {
            try installer.install(plan)
            log.info("Installed the hook")
            return nil
        } catch {
            return logged(error, action: "install the hook")
        }
    }

    /// Removes the hook from `profile`'s settings file.
    func uninstall(_ profile: ClaudeProfile) -> Result<HookUninstallResult, HookInstallError> {
        defer { refresh() }
        guard let installer else { return .failure(installerError ?? .toolMissing) }
        guard let file = profile.settingsFile else { return .failure(.outsideAllowedFolder) }
        do {
            let result = try installer.uninstall(settingsFile: file)
            log.info("Uninstalled the hook, identical: \(result.isIdentical, privacy: .public)")
            return .success(result)
        } catch {
            return .failure(logged(error, action: "uninstall the hook"))
        }
    }

    /// `error` as the installer's own, logged by its case alone: its context names a path.
    private func logged(_ error: any Error, action: StaticString) -> HookInstallError {
        let error = error as? HookInstallError ?? .writeFailed
        log.error("Could not \(action.description, privacy: .public): \(String(describing: error), privacy: .public)")
        return error
    }
}

extension HookSetup {
    /// Three sample profiles in no real folder, for previews: Acme and Globex
    /// share one settings file with the hook installed, and Personal has none.
    /// Its installer may touch no file.
    static var sample: HookSetup {
        let installer = Result<HookInstaller, any Error> {
            try HookInstaller(
                command: HookCommand(toolPath: Bundle.main.bundleURL.appending(path: "Contents/Helpers/dontburn-hook")
                    .path(percentEncoded: false), target: .release),
                directory: FileManager.default.temporaryDirectory,
                allowedFolder: nil,
            )
        }.mapError { _ in HookInstallError.unsafeToolPath }
        let setup = HookSetup(isDev: false, home: nil, allowedFolder: nil, installer: installer, defaults: .standard)
        let shared = "~/.claude-shared/settings.json"
        setup.profiles = [
            ClaudeProfile(folder: "~/.claude-acme", settingsFile: shared),
            ClaudeProfile(folder: "~/.claude-globex", settingsFile: shared),
            ClaudeProfile(folder: "~/.claude-personal", settingsFile: "~/.claude-personal/settings.json"),
        ]
        setup.isSample = true
        setup.statuses = [
            "~/.claude-acme": .installed,
            "~/.claude-globex": .installed,
            "~/.claude-personal": .notInstalled,
        ]
        return setup
    }
}
