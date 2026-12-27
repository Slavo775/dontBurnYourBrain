@testable import DontBurnCore
import Foundation
import SwiftData

// Stores of older versions, written the way the build that knew no newer one wrote them.

/// `Plan` as it stood while `Last` was its newest version. Released versions
/// and stages never change, so it is the first ones of today's plan.
enum PlanUpTo<Plan: SchemaMigrationPlan, Last: VersionedSchema>: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(Plan.schemas.prefix(count))
    }

    static var stages: [MigrationStage] {
        Array(Plan.stages.prefix(count - 1))
    }

    /// How many versions it knew.
    private static var count: Int {
        guard let last = Plan.schemas.firstIndex(where: { ObjectIdentifier($0) == ObjectIdentifier(Last.self) })
        else { preconditionFailure("\(Plan.self) does not know \(Last.self)") }
        return last + 1
    }
}

/// A context on the main store in `folder`, as the build whose newest version was `Version` opens it.
func storeContext<Version: VersionedSchema>(_: Version.Type, in folder: URL) throws -> ModelContext {
    let schema = Schema(versionedSchema: Version.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    return try ModelContext(ModelContainer(
        for: schema, migrationPlan: PlanUpTo<DontBurnMigrationPlan, Version>.self, configurations: configuration,
    ))
}

/// A context on the local store in `folder`, as the build whose newest local version was `Version` opens it.
func localStoreContext<Version: VersionedSchema>(_: Version.Type, in folder: URL) throws -> ModelContext {
    let schema = Schema(versionedSchema: Version.self)
    let url = folder.appending(path: ModelStore.localFileName)
    let configuration = ModelConfiguration("Local", schema: schema, url: url, cloudKitDatabase: .none)
    return try ModelContext(ModelContainer(
        for: schema, migrationPlan: PlanUpTo<LocalMigrationPlan, Version>.self, configurations: configuration,
    ))
}
