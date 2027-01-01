@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #261: the app opens the stores of 0.5.0 and later. An older one is not
// opened and not changed, and its error says so, unlike that of a file that is
// no store. Each store lives in a temporary folder that is removed afterwards.

/// The main store before version 7: without time off and accepted proposals.
/// The models are those of version 9, as the older ones are gone.
private enum OldSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(6, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            SchemaV9.Workspace.self, SchemaV9.Project.self, SchemaV9.TimeBlock.self, SchemaV9.TimeEntry.self,
            SchemaV9.FocusPreset.self, SchemaV9.TrackerAccount.self, SchemaV9.IssueLink.self, ReviewChange.self,
            SchemaV9.WorklogPush.self,
        ]
    }
}

/// The local store of 0.2.0 to 0.4.0, which kept only the projects' folders.
private enum OldLocalSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [ProjectFolder.self]
    }
}

/// A context on the store file `name` in `folder`, as a build that knew only `version` opens it.
private func oldContext(_ version: any VersionedSchema.Type, _ name: String, in folder: URL) throws -> ModelContext {
    let schema = Schema(versionedSchema: version)
    let configuration = ModelConfiguration(schema: schema, url: folder.appending(path: name), cloudKitDatabase: .none)
    return try ModelContext(ModelContainer(for: schema, configurations: configuration))
}

@Test func `a store from before 0.5.0 is not opened, its error says so, and it keeps what it holds`() throws {
    try withTemporaryFolder { folder in
        do {
            let old = try oldContext(OldSchema.self, ModelStore.fileName, in: folder.url)
            old.insert(SchemaV9.Workspace(name: "Acme", color: .teal))
            try old.save()
        }

        for _ in 1 ... 2 {
            #expect(throws: ModelStoreError.tooOld) { try ModelStore.onDisk(in: folder.url) }
        }

        let old = try oldContext(OldSchema.self, ModelStore.fileName, in: folder.url)
        #expect(try old.fetch(FetchDescriptor<SchemaV9.Workspace>()).map(\.name) == ["Acme"])
    }
}

@Test func `a local store from before 0.5.0 is not opened, its error says so, and it keeps its folders`() throws {
    try withTemporaryFolder { folder in
        do {
            let old = try oldContext(OldLocalSchema.self, ModelStore.localFileName, in: folder.url)
            old.insert(ProjectFolder(projectID: UUID(), path: "~/code/acme-web"))
            try old.save()
        }

        for _ in 1 ... 2 {
            #expect(throws: ModelStoreError.tooOld) { try ModelStore.localOnDisk(in: folder.url) }
        }

        let old = try oldContext(OldLocalSchema.self, ModelStore.localFileName, in: folder.url)
        #expect(try old.fetch(FetchDescriptor<ProjectFolder>()).map(\.path) == ["~/code/acme-web"])
    }
}

@Test func `a file that is no store fails with the error it came with, not as one that is too old`() throws {
    try withTemporaryFolder { folder in
        let file = folder.url.appending(path: ModelStore.fileName)
        let bytes = Data("no store at all".utf8)
        try bytes.write(to: file)

        let error = #expect(throws: (any Error).self) { try ModelStore.onDisk(in: folder.url) }

        #expect(!(error is ModelStoreError))
        #expect(try Data(contentsOf: file) == bytes)
    }
}

@Test(arguments: DontBurnMigrationPlan.schemas.indices)
func `a store of every version since 0.5.0 opens in the current one`(index: Int) throws {
    let version = DontBurnMigrationPlan.schemas[index]
    try withTemporaryFolder { folder in
        do {
            _ = try storeContext(version, in: folder.url)
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        #expect(try context.fetchCount(FetchDescriptor<Workspace>()) == 0)
    }
}

@Test func `no version since the oldest one lacks a model of it, and one with fewer models is from before it`() {
    for plan in [DontBurnMigrationPlan.self, LocalMigrationPlan.self] as [any SchemaMigrationPlan.Type] {
        guard let oldest = plan.schemas.first else {
            Issue.record("\(plan) knows no version")
            continue
        }
        for version in plan.schemas {
            let names = Set(Schema(versionedSchema: version).entities.map(\.name))
            #expect(!StoreAge.lacksModel(of: oldest, among: names), "\(version)")
        }
        let names = Schema(versionedSchema: oldest).entities.map(\.name)
        #expect(StoreAge.lacksModel(of: oldest, among: Set(names.dropFirst())))
        #expect(!StoreAge.lacksModel(of: oldest, among: []))
    }
}
