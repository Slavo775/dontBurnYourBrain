import Foundation

/// What one install changed, kept in the app's own folder for its uninstall.
public struct HookInstallRecord: Codable, Equatable, Sendable {
    /// The real path of the settings file.
    public var settingsFile: String
    /// The inode of the file the install left.
    public var inode: UInt64
    /// The command the install wrote.
    public var command: String
    /// Whether the install added the `hooks` key.
    public var createdHooks: Bool
    /// The event lists the install added.
    public var createdEvents: [String]
    /// Whether the file had zero bytes before the install.
    public var wasEmpty: Bool
    /// What the file held before the install, or `nil` in a record of an
    /// older version, which kept a copy of the whole file beside it instead.
    public var original: HookOriginal?
}

/// The installs on record: one file each in a folder of the app's own,
/// readable by this user alone.
///
/// An older version also kept a copy of each settings file there, which can
/// hold tokens. ``migrateCopies()`` takes those out.
struct HookRecords {
    /// The folder of the records, made with the first one.
    let folder: URL

    /// The install into the settings file at the real `path`, or `nil` when none is on record.
    func install(into path: String) -> (id: String, record: HookInstallRecord)? {
        for id in ids(ofFilesEnding: ".json") {
            // A record that cannot be read names no file.
            if let record = record(withID: id), record.settingsFile == path {
                return (id, record)
            }
        }
        return nil
    }

    /// Whether no install is on record. Reads the folder's names only.
    var isEmpty: Bool {
        ids(ofFilesEnding: ".json").isEmpty
    }

    /// Keeps `record` under a new id, which it returns.
    func add(_ record: HookInstallRecord) throws -> String {
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try writeNewFile(JSONEncoder().encode(record), at: path(id), mode: 0o600)
        return id
    }

    /// Forgets the record `id`, as after its uninstall.
    func remove(_ id: String) {
        try? FileManager.default.removeItem(atPath: path(id)) // Names an install that is no longer in the file.
    }

    /// Writes `record` beside the one kept under `id`, for ``commit(_:over:)``.
    func stage(_ record: HookInstallRecord, for id: String) throws -> String {
        let next = folder.appending(path: "\(id).\(UUID().uuidString).tmp").path(percentEncoded: false)
        do {
            _ = try writeNewFile(JSONEncoder().encode(record), at: next, mode: 0o600)
        } catch {
            unlink(next)
            throw error
        }
        return next
    }

    /// Renames the record written at `next` over the one kept under `id`.
    /// When it can't, `next` goes and the old record stays.
    func commit(_ next: String, over id: String) throws {
        guard rename(next, path(id)) == 0 else {
            unlink(next)
            throw HookInstallError.writeFailed
        }
    }

    /// Takes the copies of settings files that an older version kept out of
    /// the folder. A record gets what its copy tells first, see
    /// ``HookOriginal``. A copy with no record was kept after an uninstall
    /// whose file differed, and has nothing left to be compared with. One
    /// whose record cannot be written stays until the next time.
    func migrateCopies() {
        for id in ids(ofFilesEnding: ".backup") {
            let copy = folder.appending(path: "\(id).backup", directoryHint: .notDirectory)
            if var record = record(withID: id), record.original == nil {
                // A copy that cannot be read tells nothing, and is not worth keeping for that.
                record.original = (try? Data(contentsOf: copy)).map(HookOriginal.init)
                guard let next = try? stage(record, for: id), (try? commit(next, over: id)) != nil else { continue }
            }
            try? FileManager.default.removeItem(at: copy) // Tried again at the next install or uninstall.
        }
    }

    private func record(withID id: String) -> HookInstallRecord? {
        guard let data = try? Data(contentsOf: URL(filePath: path(id))) else { return nil }
        return try? JSONDecoder().decode(HookInstallRecord.self, from: data)
    }

    /// The ids of the files in the folder with this `ending`, in order.
    private func ids(ofFilesEnding ending: String) -> [String] {
        // No folder yet means no install yet.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names.sorted().filter { $0.hasSuffix(ending) }.map { String($0.dropLast(ending.count)) }
    }

    private func path(_ id: String) -> String {
        folder.appending(path: "\(id).json", directoryHint: .notDirectory).path(percentEncoded: false)
    }
}
