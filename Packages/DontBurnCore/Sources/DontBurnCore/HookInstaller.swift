import Foundation

/// Whether the hook is in a settings file.
public enum HookStatus: Equatable, Sendable {
    /// Neither installed nor found.
    case notInstalled
    /// Installed by this app, and on record, so it can be uninstalled.
    case installed
    /// Installed by this app and on record, by a version that handled fewer
    /// events, so an event's list lacks the hook. Uninstalling and installing
    /// again adds it.
    case outdated
    /// Installed by this app and on record, but with the command of a copy of
    /// the app at another place, as after the app was moved or renamed, so
    /// the file may run a command that is gone. Installing again points it at this copy.
    case stale
    /// A hook of this app's tool is in the file, but no install of it is on
    /// record, as when it was added by hand. It is removed by hand too.
    case foundWithoutRecord
    /// The file lies outside the folder this build may read, so it was never looked at.
    case outOfReach

    /// Whether the hook was found in the file, whoever put it there.
    public var isFound: Bool {
        switch self {
        case .installed, .outdated, .stale, .foundWithoutRecord: true
        case .notInstalled, .outOfReach: false
        }
    }
}

/// One line that an install adds to a settings file or takes from it.
public struct ChangedLine: Equatable, Sendable {
    /// Whether the line is added or taken out.
    public enum Kind: Equatable, Sendable {
        /// The line is new.
        case added
        /// The line goes.
        case removed
    }

    /// Added or removed.
    public let kind: Kind
    /// The line's number, from 1: in the new text for an added line, in the old one for a removed line.
    public let number: Int
    /// The line, without its newline.
    public let text: String
}

/// An install shown to the user before it is written.
public struct HookInstallPlan: Equatable, Sendable {
    /// The real path of the settings file, with every symlink resolved.
    public let settingsFile: String
    /// The file's bytes as they were read.
    public let original: Data
    /// The new bytes and what the install creates.
    public let edit: HookSettingsEdit

    /// The lines that change, in the order of the file: every line removed
    /// and every line added, as the shortest line diff finds them.
    public var changedLines: [ChangedLine] {
        func lines(_ data: Data) -> [String] {
            // Both texts passed the round trip, so both are valid UTF-8.
            let text = String(validating: data, as: UTF8.self) ?? ""
            return text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        }
        let old = lines(original)
        let new = lines(edit.data)
        var removed: [Int: String] = [:]
        var inserted: [Int: String] = [:]
        for change in new.difference(from: old) {
            switch change {
            case let .remove(offset, line, _): removed[offset] = line
            case let .insert(offset, line, _): inserted[offset] = line
            }
        }
        var changes: [ChangedLine] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.count || newIndex < new.count {
            if let line = removed[oldIndex] {
                changes.append(ChangedLine(kind: .removed, number: oldIndex + 1, text: line))
                oldIndex += 1
            } else if let line = inserted[newIndex] {
                changes.append(ChangedLine(kind: .added, number: newIndex + 1, text: line))
                newIndex += 1
            } else {
                oldIndex += 1
                newIndex += 1
            }
        }
        return changes
    }
}

/// What an uninstall left.
public struct HookUninstallResult: Equatable, Sendable {
    /// Whether the settings file is byte for byte what it was before the install.
    public let isIdentical: Bool
    /// The top-level keys whose value differs from before the install.
    /// Empty when the file is identical, or differs only in order or formatting.
    public let differingKeys: [String]
    /// Whether another file stands at the path since the install, as when an
    /// app wrote the settings by replacing the file.
    public let wasReplaced: Bool
    /// Whether the file held nothing of the install to take out, as when its
    /// groups were taken out or changed by hand, so the uninstall wrote nothing.
    public let removedNothing: Bool
}

/// Installs the hook into Claude Code settings files and removes it again.
///
/// Every file it touches is resolved to its real path first, so a symlinked
/// `settings.json` has its target written and the link is never replaced.
/// It writes atomically: a new file beside the target, flushed to the disk
/// with the target's mode, renamed over it. A file with more than one hard
/// link is refused, since the rename would split it. Its records live in
/// ``folderName`` inside `directory`, the app's own folder, never in a
/// profile, readable by this user alone. No copy of a settings file is kept,
/// since it can hold tokens, see ``HookOriginal``. The copies an older
/// version kept go at the next install or uninstall.
public struct HookInstaller: Sendable {
    /// The folder inside the app's own folder that holds the records.
    public static let folderName = "HookInstalls"

    /// The command written into a settings file.
    public let command: HookCommand
    private let records: HookRecords
    private let scope: SettingsScope

    /// An installer that writes `command`, keeps its records in `directory`,
    /// the app's own folder, and touches only files inside `allowedFolder`.
    ///
    /// `allowedFolder` is `/` for the Release build, the stand-in folder for
    /// the Dev build, and `nil` for a Dev build without one, which may touch no file.
    public init(command: HookCommand, directory: URL, allowedFolder: String?) {
        self.command = command
        records = HookRecords(folder: directory.appending(path: Self.folderName, directoryHint: .isDirectory))
        scope = SettingsScope(allowedFolder)
    }

    /// Whether an install is on record, whatever its file. Reads no settings file.
    public var hasInstall: Bool {
        !records.isEmpty
    }

    /// Whether the hook is in the settings file at `path`, in any spelling,
    /// whether an install on record has another command than this copy's,
    /// and whether one lacks an event the hook handles now while the file
    /// still holds some of its groups. One whose groups are all gone, as when
    /// they were taken out by hand, shows as installed.
    ///
    /// A file outside the allowed folder is ``HookStatus/outOfReach`` and is
    /// never read. One that cannot be read counts as not installed, and
    /// ``plan(forSettingsFile:)`` then says why.
    public func status(ofSettingsFile path: String) -> HookStatus {
        guard let path = scope.resolve(path) else { return .outOfReach }
        if let found = records.install(into: path) {
            // The command names the app's path, so a copy at another place has another one.
            guard found.record.command == command.text else { return .stale }
            // A file that cannot be read shows as installed. Uninstall then names the reason.
            guard let file = try? SettingsFile(path: path),
                  let events = HookSettings.events(runningOnly: found.record.command, in: file.data),
                  !events.isEmpty, events.count < HookEvent.handledNames.count
            else { return .installed }
            return .outdated
        }
        // A file that cannot be read shows as not installed. Install then names the reason.
        guard let file = try? SettingsFile(path: path) else { return .notInstalled }
        let isFound = HookSettings.commands(in: file.data).contains { $0.contains(command.toolName) }
        return isFound ? .foundWithoutRecord : .notInstalled
    }

    /// The command of the ``HookStatus/stale`` install on record for the
    /// settings file at `path`, which runs a copy of the app at another place,
    /// or `nil` when the install there runs this copy's command, none is on
    /// record, or the file is out of reach.
    public func staleCommand(ofSettingsFile path: String) -> String? {
        recordedCommand(ofSettingsFile: path).flatMap { $0 == command.text ? nil : $0 }
    }

    /// The command the install on record for the settings file at `path`
    /// wrote, or `nil` when none is on record or the file is out of reach.
    /// It differs from this copy's command when the install is ``HookStatus/stale``.
    public func recordedCommand(ofSettingsFile path: String) -> String? {
        scope.resolve(path).flatMap { records.install(into: $0)?.record.command }
    }

    /// The install into the settings file at `path`, for the user to confirm. Writes nothing.
    ///
    /// When the install on record is ``HookStatus/stale``, the plan replaces
    /// it: its groups are taken out as ``uninstall(settingsFile:)`` takes them
    /// out, and this copy's are added as a first install adds them, so only
    /// the command differs. Throws ``HookInstallError/outsideAllowedFolder``,
    /// ``HookInstallError/toolMissing`` when the command's tool is not an
    /// executable file, ``HookInstallError/alreadyInstalled`` when an install
    /// of this command into the file is on record, ``HookInstallError/hardLinked``,
    /// the errors of reading it, and those of
    /// ``HookSettings/installing(command:marker:into:)``.
    public func plan(forSettingsFile path: String) throws -> HookInstallPlan {
        guard let path = scope.resolve(path) else { throw HookInstallError.outsideAllowedFolder }
        guard FileManager.default.isExecutableFile(atPath: command.toolPath) else { throw HookInstallError.toolMissing }
        let stale = records.install(into: path)?.record
        guard stale?.command != command.text else { throw HookInstallError.alreadyInstalled }
        let file = try SettingsFile.writable(path)
        let current = try stale?.removed(from: file.data) ?? file.data
        let edit = try HookSettings.installing(command: command.text, marker: command.toolName, into: current)
        return HookInstallPlan(settingsFile: path, original: file.data, edit: edit)
    }

    /// Writes `plan`, which the user confirmed.
    ///
    /// Keeps a record first, with what the file held, then renames the new
    /// file over the settings file. A plan that replaces a
    /// ``HookStatus/stale`` install keeps what the file held before the first
    /// install, and points its record at this copy's command and the new file. Throws
    /// ``HookInstallError/changedMeanwhile`` when the file no longer holds
    /// what the plan read, and ``HookInstallError/writeFailed`` when a file
    /// cannot be written. Either way the settings file is unchanged, and so
    /// are the records, with one exception: when a stale
    /// install's new record cannot be renamed over the old one after the
    /// settings file was written, which only a disk error causes, it throws
    /// ``HookInstallError/writeFailed`` with the file already holding this
    /// copy's command and the record still naming the old one.
    public func install(_ plan: HookInstallPlan) throws {
        guard let path = scope.resolve(plan.settingsFile) else { throw HookInstallError.outsideAllowedFolder }
        guard FileManager.default.isExecutableFile(atPath: command.toolPath) else { throw HookInstallError.toolMissing }
        records.migrateCopies()
        let stale = records.install(into: path)
        guard stale?.record.command != command.text else { throw HookInstallError.alreadyInstalled }
        let file = try SettingsFile.writable(path)
        // This also covers a record that came or went since the plan: one that
        // came changed the file, and one that went leaving the file as it was
        // had no groups in it, so the plan is what a first install's would be.
        guard file.data == plan.original else { throw HookInstallError.changedMeanwhile }
        let staged = try file.stage(plan.edit.data)
        if let stale {
            try replace(stale, in: file, with: staged, creating: plan.edit)
            return
        }
        var id: String?
        do {
            id = try records.add(HookInstallRecord(
                settingsFile: path,
                inode: staged.inode,
                command: command.text,
                createdHooks: plan.edit.createdHooks,
                createdEvents: plan.edit.createdEvents,
                wasEmpty: plan.edit.wasEmpty,
                original: HookOriginal(plan.original),
            ))
            try file.replace(with: staged)
        } catch {
            unlink(staged.path)
            // Added under a new id just now, so only this install's own goes.
            if let id {
                records.remove(id)
            }
            throw error as? HookInstallError ?? .writeFailed
        }
    }

    /// Removes the hook the recorded install put into the settings file at `path`.
    ///
    /// Takes out only the groups whose command is the recorded one, from the
    /// lists of the events the install writes to, then only the containers
    /// the install created, and keeps every other change. When
    /// another file stands at the path since the install, its own groups are
    /// taken out all the same, and the result says so. Then compares the file
    /// with what it held before the install, and the record goes.
    ///
    /// Throws ``HookInstallError/notInstalled`` when no install into the file
    /// is on record, ``HookInstallError/hardLinked``, and the errors of
    /// reading and checking it, which keep the record.
    public func uninstall(settingsFile path: String) throws -> HookUninstallResult {
        guard let path = scope.resolve(path) else { throw HookInstallError.outsideAllowedFolder }
        records.migrateCopies()
        guard let found = records.install(into: path) else { throw HookInstallError.notInstalled }
        let file = try SettingsFile.writable(path)
        let updated = try found.record.removed(from: file.data)
        let removedNothing = updated == file.data
        if !removedNothing {
            let staged = try file.stage(updated)
            do {
                try file.replace(with: staged)
            } catch {
                unlink(staged.path)
                throw error
            }
        }
        records.remove(found.id)
        // A record that does not know what the file held can only report a difference.
        let original = found.record.original
        return HookUninstallResult(
            isIdentical: original?.isIdentical(to: updated) == true,
            differingKeys: original?.differingKeys(in: updated) ?? [],
            wasReplaced: file.inode != found.record.inode,
            removedNothing: removedNothing,
        )
    }

    /// Renames `staged` over the settings file, then a record with this
    /// copy's command and the new inode over the `stale` one.
    ///
    /// The record keeps what the file held before the first install and what
    /// that install created, and adds what `edit` created, as the lists of
    /// events the stale install's version did not handle, so an uninstall
    /// takes out both and still compares the file with what it was before the
    /// first install. When the settings file cannot be written, it and the
    /// record are unchanged.
    private func replace(
        _ stale: (id: String, record: HookInstallRecord),
        in file: SettingsFile,
        with staged: SettingsFile.Staged,
        creating edit: HookSettingsEdit,
    ) throws {
        var record = stale.record
        record.command = command.text
        record.inode = staged.inode
        record.createdHooks = record.createdHooks || edit.createdHooks
        record.wasEmpty = record.wasEmpty || edit.wasEmpty
        record.createdEvents += edit.createdEvents.filter { !stale.record.createdEvents.contains($0) }
        let next: String
        do {
            next = try records.stage(record, for: stale.id)
        } catch {
            unlink(staged.path)
            throw error as? HookInstallError ?? .writeFailed
        }
        do {
            try file.replace(with: staged)
        } catch {
            unlink(staged.path)
            unlink(next)
            throw error as? HookInstallError ?? .writeFailed
        }
        // ponytail: when this rename fails, after the settings file was
        // written, the file runs this copy's command while the record keeps
        // the old one, so the row stays stale, Install again is refused, and
        // Uninstall only clears the record. A rename in the app's own folder fails only on a disk error. Write
        // the old text back here if it is ever seen.
        try records.commit(next, over: stale.id)
    }
}

private extension HookInstallRecord {
    /// The settings `data` without this install's groups, and without the
    /// containers it created once they are empty.
    func removed(from data: Data) throws -> Data {
        try HookSettings.uninstalling(
            command: command, createdHooks: createdHooks, createdEvents: createdEvents, wasEmpty: wasEmpty, from: data,
        )
    }
}
