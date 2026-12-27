import Foundation
import SwiftData

/// How the store moves from one schema version to the next.
///
/// A later version adds its schema and a stage here. Version 1 is what the
/// stores of v0.1.0 hold, version 2 what those of v0.3.0 hold, version 9
/// what those of v0.5.0 hold, version 15 what those of v0.5.2 hold and
/// version 16 what those of v0.5.3 and v0.5.4 hold, so
/// none ever changes. Dev stores already hold
/// versions 3 to 11, so they do not change either.
public enum DontBurnMigrationPlan: SchemaMigrationPlan {
    /// Every schema version, oldest first.
    public static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self,
            SchemaV8.self, SchemaV9.self, SchemaV10.self, SchemaV11.self, SchemaV12.self, SchemaV13.self,
            SchemaV14.self, SchemaV15.self, SchemaV16.self, SchemaV17.self, SchemaV18.self, SchemaV19.self,
            SchemaV20.self,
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
        // default and a model, and version 20 two models.
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
            .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
            .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self),
            .lightweight(fromVersion: SchemaV8.self, toVersion: SchemaV9.self),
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
        ]
    }
}

/// How the local store, the one this Mac keeps for itself, moves from one
/// schema version to the next.
///
/// Version 1 is what the local stores of v0.2.0 to v0.4.0 hold, and version 3
/// what those of v0.5.1 hold, so neither ever changes.
public enum LocalMigrationPlan: SchemaMigrationPlan {
    /// Every local schema version, oldest first.
    public static var schemas: [any VersionedSchema.Type] {
        [LocalSchemaV1.self, LocalSchemaV2.self, LocalSchemaV3.self, LocalSchemaV4.self]
    }

    /// The steps between versions.
    public static var stages: [MigrationStage] {
        // Versions 2 and 3 only add a model, and version 4 a model and
        // fields with defaults, so SwiftData moves the rest by itself.
        [
            .lightweight(fromVersion: LocalSchemaV1.self, toVersion: LocalSchemaV2.self),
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
        Schema(versionedSchema: SchemaV20.self)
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
    /// SwiftData's default location.
    public static func onDisk(in directory: URL) throws -> ModelContainer {
        let url = try storeURL(fileName, in: directory)
        return try container(ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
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
    /// Creates `directory` when it is missing.
    public static func localOnDisk(in directory: URL) throws -> ModelContainer {
        let url = try storeURL(localFileName, in: directory)
        // Never synced, so `.none` stays here when sync arrives.
        return try localContainer(ModelConfiguration("Local", schema: localSchema, url: url, cloudKitDatabase: .none))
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
