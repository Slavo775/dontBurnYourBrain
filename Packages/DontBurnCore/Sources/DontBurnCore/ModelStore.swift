import Foundation
import SwiftData

/// How the store moves from one schema version to the next.
///
/// A later version adds its schema and a stage here. Version 9 is what the
/// stores of v0.5.0 hold, version 14 what those of v0.5.1 hold, version 15
/// what those of v0.5.2 hold, version 16 what those of v0.5.3 and v0.5.4 hold
/// and version 20 what those of v0.5.5 hold, so none ever changes. Dev stores
/// hold the versions between, so those do not change either. The plan starts at
/// version 9, the oldest a store may have, see ``ModelStoreError/tooOld``.
public enum DontBurnMigrationPlan: SchemaMigrationPlan {
    /// Every schema version, oldest first.
    public static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV9.self, SchemaV10.self, SchemaV11.self, SchemaV12.self, SchemaV13.self, SchemaV14.self,
            SchemaV15.self, SchemaV16.self, SchemaV17.self, SchemaV18.self, SchemaV19.self, SchemaV20.self,
            SchemaV21.self,
        ]
    }

    /// The steps between versions.
    public static var stages: [MigrationStage] {
        // Up to version 12 only added models and fields, each with a default
        // or optional, so SwiftData fills them in by itself. Version 13 drops
        // the planned breaks, after its step folded each into a block,
        // versions 14 and 15 add optional fields again, version 16 a model, a
        // field with a default and an optional relationship, versions 17 and 18
        // a field with a default each and optional ones, version 19 one with a
        // default and a model, version 20 two models, and version 21 an
        // optional field.
        [
            .lightweight(fromVersion: SchemaV9.self, toVersion: SchemaV10.self),
            .lightweight(fromVersion: SchemaV10.self, toVersion: SchemaV11.self),
            .lightweight(fromVersion: SchemaV11.self, toVersion: SchemaV12.self),
            .custom(
                fromVersion: SchemaV12.self, toVersion: SchemaV13.self, willMigrate: SchemaV12.foldBreaks(in:),
                didMigrate: nil,
            ),
            .lightweight(fromVersion: SchemaV13.self, toVersion: SchemaV14.self),
            .lightweight(fromVersion: SchemaV14.self, toVersion: SchemaV15.self),
            .lightweight(fromVersion: SchemaV15.self, toVersion: SchemaV16.self),
            .lightweight(fromVersion: SchemaV16.self, toVersion: SchemaV17.self),
            .lightweight(fromVersion: SchemaV17.self, toVersion: SchemaV18.self),
            .lightweight(fromVersion: SchemaV18.self, toVersion: SchemaV19.self),
            .lightweight(fromVersion: SchemaV19.self, toVersion: SchemaV20.self),
            .lightweight(fromVersion: SchemaV20.self, toVersion: SchemaV21.self),
        ]
    }
}

/// How the local store, the one this Mac keeps for itself, moves from one
/// schema version to the next.
///
/// Version 2 is what the local stores of v0.5.0 hold, version 3 what those of
/// v0.5.1 hold and version 4 what those since v0.5.2 hold, so none ever
/// changes. The plan starts at version 2, the oldest a local store may have.
public enum LocalMigrationPlan: SchemaMigrationPlan {
    /// Every local schema version, oldest first.
    public static var schemas: [any VersionedSchema.Type] {
        [LocalSchemaV2.self, LocalSchemaV3.self, LocalSchemaV4.self]
    }

    /// The steps between versions.
    public static var stages: [MigrationStage] {
        // Version 3 only adds a model, and version 4 a model and fields with
        // defaults, so SwiftData moves the rest by itself.
        [
            .lightweight(fromVersion: LocalSchemaV2.self, toVersion: LocalSchemaV3.self),
            .lightweight(fromVersion: LocalSchemaV3.self, toVersion: LocalSchemaV4.self),
        ]
    }
}

/// The one place that builds the model containers: the synced store and the
/// local store.
///
/// Sync is off until phase 6, so every configuration sets `cloudKitDatabase`
/// to `.none` on purpose. The local store keeps `.none` for good: what it holds,
/// such as folder paths, belongs to this Mac and is never synced.
public enum ModelStore {
    /// The store file's name inside the store's folder.
    public static let fileName = "DontBurn.store"

    /// The local store file's name, next to ``fileName`` in the same folder.
    public static let localFileName = "Local.store"

    /// The current schema.
    public static var schema: Schema {
        Schema(versionedSchema: SchemaV21.self)
    }

    /// The current local schema.
    public static var localSchema: Schema {
        Schema(versionedSchema: LocalSchemaV4.self)
    }

    /// A container kept only in memory, for tests, previews and the sample data.
    public static func inMemory() throws -> ModelContainer {
        try container(ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
    }

    /// A container whose store is ``fileName`` inside `directory`.
    ///
    /// Creates `directory` when it is missing. Pass the folder from
    /// ``StoreLocation/directory(bundleIdentifier:applicationSupport:)``, never
    /// SwiftData's default location. Throws ``ModelStoreError/tooOld`` for a
    /// store from before the versions the app opens, and leaves it as it is.
    public static func onDisk(in directory: URL) throws -> ModelContainer {
        let url = try storeURL(fileName, in: directory)
        return try opening(url, along: DontBurnMigrationPlan.self) {
            try container(ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        }
    }

    /// A local container kept only in memory, for tests, previews and the sample data.
    public static func localInMemory() throws -> ModelContainer {
        // Never synced, so `.none` stays here when sync arrives.
        try localContainer(ModelConfiguration(
            "Local", schema: localSchema, isStoredInMemoryOnly: true, cloudKitDatabase: .none,
        ))
    }

    /// A local container whose store is ``localFileName`` inside `directory`,
    /// the same folder ``onDisk(in:)`` gets.
    ///
    /// Creates `directory` when it is missing. Throws ``ModelStoreError/tooOld``
    /// as ``onDisk(in:)`` does.
    public static func localOnDisk(in directory: URL) throws -> ModelContainer {
        let url = try storeURL(localFileName, in: directory)
        return try opening(url, along: LocalMigrationPlan.self) {
            // Never synced, so `.none` stays here when sync arrives.
            try localContainer(ModelConfiguration("Local", schema: localSchema, url: url, cloudKitDatabase: .none))
        }
    }

    /// What `open` returns for the store at `url`, or why it failed: that the
    /// store is from before the oldest version of `plan`, or the error as it came.
    private static func opening(
        _ url: URL, along plan: any SchemaMigrationPlan.Type, _ open: () throws -> ModelContainer,
    ) throws -> ModelContainer {
        do {
            return try open()
        } catch {
            throw StoreAge.isBefore(plan, at: url) ? ModelStoreError.tooOld : error
        }
    }

    private static func storeURL(_ name: String, in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: name, directoryHint: .notDirectory)
    }

    private static func container(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: DontBurnMigrationPlan.self, configurations: configuration)
    }

    private static func localContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: localSchema, migrationPlan: LocalMigrationPlan.self, configurations: configuration)
    }
}
