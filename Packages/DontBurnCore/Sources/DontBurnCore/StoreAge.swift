import CoreData
import SwiftData

/// Why a store was not opened, when the app can say more than that it failed.
public enum ModelStoreError: Error, Equatable, Sendable {
    /// The store is from a release before 0.5.0, which wrote the oldest
    /// versions the app opens, ``SchemaV9`` and ``LocalSchemaV2``. Nothing in
    /// it was changed. 0.5.0 to 0.5.4 open it and move it on, and then the
    /// app opens it too.
    case tooOld
}

/// How old a store on disk is, read from what Core Data keeps beside its data.
enum StoreAge {
    /// Whether the store at `url` is from a release before the oldest version
    /// `plan` knows. A store that cannot be read is not said to be old.
    static func isBefore(_ plan: any SchemaMigrationPlan.Type, at url: URL) -> Bool {
        // The names of the store's models, each with a digest of its fields. No data is read.
        guard let oldest = plan.schemas.first,
              let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(
                  type: .sqlite, at: url, options: [NSReadOnlyPersistentStoreOption: true],
              ),
              let digests = metadata[NSStoreModelVersionHashesKey] as? [String: Any]
        else { return false }
        return lacksModel(of: oldest, among: Set(digests.keys))
    }

    /// Whether `names`, a store's models, lack one of `oldest`. Each release
    /// before it had fewer models, and none since has dropped one of those.
    /// Version 8, which only Dev builds before 0.5.0 wrote, had the same ones,
    /// so a store of theirs is not told apart from one that cannot be read.
    static func lacksModel(of oldest: any VersionedSchema.Type, among names: Set<String>) -> Bool {
        !names.isEmpty && !Set(Schema(versionedSchema: oldest).entities.map(\.name)).isSubset(of: names)
    }
}
