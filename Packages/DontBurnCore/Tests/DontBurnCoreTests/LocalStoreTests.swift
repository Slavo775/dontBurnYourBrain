@testable import DontBurnCore
import Foundation
import SQLite3
import SwiftData
import Testing

/// 2026-01-15 08:41:30 UTC, the sample data's now.
private let sampleNow = Date(timeIntervalSince1970: 1_768_466_490)

// MARK: - The local store

/// Whether `configuration` names no iCloud database. `CloudKitDatabase` is
/// not `Equatable`, so its description is compared.
private func neverSynced(_ configuration: ModelConfiguration) -> Bool {
    String(describing: configuration.cloudKitDatabase) == String(describing: ModelConfiguration.CloudKitDatabase.none)
}

@Test func `a configuration that may sync is told apart from one that never does`() {
    let synced = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .automatic)
    let local = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)

    #expect(!neverSynced(synced))
    #expect(neverSynced(local))
}

@Test func `the local store in memory is never synced and keeps only its four local models`() throws {
    let container = try ModelStore.localInMemory()
    let configuration = try #require(container.configurations.first)

    #expect(container.configurations.count == 1)
    #expect(configuration.isStoredInMemoryOnly)
    #expect(neverSynced(configuration))
    #expect(Set(container.schema.entities.map(\.name)) == [
        "ProjectFolder", "CalendarChoice", "SkippedMeeting", "MeetingsMonth",
    ])
    // A mark keeps a key and a flag only: no title, attendee or time.
    let mark = try #require(container.schema.entities.first { $0.name == "SkippedMeeting" })
    #expect(Set(mark.attributes.map(\.name)) == ["id", "key", "isSeries"])
    #expect(mark.relationships.isEmpty)
}

@Test func `the local store on disk is Local.store beside the synced store, and is never synced`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)

        let local = try ModelStore.localOnDisk(in: directory)
        let synced = try ModelStore.onDisk(in: directory)

        let localURL = try #require(local.configurations.first?.url)
        let syncedURL = try #require(synced.configurations.first?.url)
        #expect(localURL.lastPathComponent == "Local.store")
        #expect(localURL.deletingLastPathComponent() == syncedURL.deletingLastPathComponent())
        #expect(try neverSynced(#require(local.configurations.first)))
        #expect(!(local.configurations.first?.isStoredInMemoryOnly ?? true))
        #expect(FileManager.default.fileExists(atPath: temporary.path("Store/Local.store")))
    }
}

@Test func `separate local stores in memory share nothing`() throws {
    let first = try ModelContext(ModelStore.localInMemory())
    first.insert(ProjectFolder(projectID: UUID(), path: "/code/acme-web"))
    try first.save()

    #expect(try ModelContext(ModelStore.localInMemory()).fetchCount(FetchDescriptor<ProjectFolder>()) == 0)
}

@Test func `the local schema moves lightly from version 1 to 2 to 3 to 4 and follows the sync-ready model rules`() {
    let schema = ModelStore.localSchema
    let folder = schema.entities.first { $0.name == "ProjectFolder" }

    #expect(LocalSchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
    #expect(LocalSchemaV2.versionIdentifier == Schema.Version(2, 0, 0))
    #expect(LocalSchemaV3.versionIdentifier == Schema.Version(3, 0, 0))
    #expect(LocalSchemaV4.versionIdentifier == Schema.Version(4, 0, 0))
    let expected: [any VersionedSchema.Type] = [
        LocalSchemaV1.self, LocalSchemaV2.self, LocalSchemaV3.self, LocalSchemaV4.self,
    ]
    #expect(LocalMigrationPlan.schemas.map { ObjectIdentifier($0) } == expected.map { ObjectIdentifier($0) })
    #expect(LocalMigrationPlan.stages.count == 3)
    for (stage, (older, newer)) in zip(LocalMigrationPlan.stages, zip(expected, expected.dropFirst())) {
        if case let .lightweight(fromVersion: source, toVersion: destination) = stage {
            #expect(ObjectIdentifier(source) == ObjectIdentifier(older))
            #expect(ObjectIdentifier(destination) == ObjectIdentifier(newer))
        } else {
            Issue.record("The stage to version \(newer.versionIdentifier) is not lightweight")
        }
    }
    #expect(Set(folder?.attributes.map(\.name) ?? []) == ["id", "projectID", "path"])
    #expect(folder?.relationships.isEmpty == true)
    #expect(schema.entities.allSatisfy { entity in
        entity.attributes.allSatisfy { ($0.defaultValue != nil || $0.isOptional) && !$0.isUnique }
            && entity.relationships.allSatisfy { $0.isOptional && ($0.inverseName != nil || $0.inverseKeyPath != nil) }
            && entity.uniquenessConstraints.isEmpty
    })
}

// MARK: - After a restart

@Test func `projects and their folders survive closing and reopening both stores on disk`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)
        let web = try temporary.make("code/acme-web")
        let mobile = try temporary.make("code/acme-web/mobile")

        do {
            let synced = try ModelContext(ModelStore.onDisk(in: directory))
            let local = try ModelContext(ModelStore.localOnDisk(in: directory))
            let acme = Workspace(name: "Acme", color: .teal)
            synced.insert(acme)
            let roster = ProjectRoster(context: synced)
            let webShop = try roster.create(baseName: "New project", in: acme)
            webShop.name = "Web shop"
            let mobileApp = try roster.create(baseName: "New project", in: acme)
            mobileApp.name = "Mobile app"
            mobileApp.isTimeTracked = false
            try synced.save()
            try roster.create(baseName: "Checkout", in: acme)
            try roster.move(in: acme, fromOffsets: [2], toOffset: 0)
            try roster.archive(webShop)
            try roster.archive(mobileApp)
            try roster.restore(mobileApp)
            let projects = try synced.fetch(FetchDescriptor<Project>())
            try ProjectFolders(context: local).add(web, to: webShop, among: projects)
            try ProjectFolders(context: local).add(mobile, to: mobileApp, among: projects)
        }

        let synced = try ModelContext(ModelStore.onDisk(in: directory))
        let local = try ModelContext(ModelStore.localOnDisk(in: directory))
        let acme = try #require(synced.fetch(FetchDescriptor<Workspace>()).first)
        let projects = try synced.fetch(FetchDescriptor<Project>())
        let active = ProjectRoster.active(projects, in: acme)
        #expect(active.map(\.name) == ["Checkout", "Mobile app"])
        #expect(active.map(\.sortOrder) == [0, 1])
        #expect(active.map(\.isTimeTracked) == [true, false])
        #expect(ProjectRoster.archived(projects, in: acme).map(\.name) == ["Web shop"])

        let folders = ProjectFolders(context: local)
        #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 2)
        #expect(try folders.project(holding: mobile + "/ios", among: projects)?.name == "Mobile app")
        #expect(try folders.project(holding: web + "/src", among: projects) == nil)
        #expect(throws: ProjectFolderError.taken(byProjectNamed: "Web shop")) {
            try folders.add(web, to: active[1], among: projects)
        }
    }
}

// MARK: - No path reaches the synced store

/// Every attribute of `schema` that could hold a path: one of type `URL`, or
/// one whose name speaks of a path, folder, directory, file, URL or bookmark.
private func pathAttributes(in schema: Schema) -> [String] {
    let words = ["path", "folder", "director", "file", "url", "bookmark"]
    let urlTypes = [ObjectIdentifier(URL.self), ObjectIdentifier(URL?.self)]
    return schema.entities.flatMap { entity in
        entity.attributes
            .filter { attribute in
                words.contains { attribute.name.lowercased().contains($0) }
                    || urlTypes.contains(ObjectIdentifier(attribute.valueType))
            }
            .map { "\(entity.name).\($0.name)" }
    }
}

@Test func `no attribute of the synced schema could hold a path`() {
    #expect(pathAttributes(in: ModelStore.schema) == [])
    #expect(!ModelStore.schema.entities.contains { $0.name == "ProjectFolder" })
}

@Test func `the synced project keeps only its name, order, three switches and tracker scope`() throws {
    let project = try #require(ModelStore.schema.entities.first { $0.name == "Project" })

    #expect(Set(project.attributes.map(\.name)) == [
        "id", "name", "sortOrder", "isArchived", "isTimeTracked", "trackerScope", "usesOwnTasks",
    ])
}

@Test func `the path walk finds the local store's path`() {
    #expect(pathAttributes(in: ModelStore.localSchema) == ["ProjectFolder.path"])
}

private struct StoreReadError: Error {
    let message: String
}

/// Every text value in every table of the SQLite store at `path`, its
/// write-ahead log included.
private func storedTexts(at path: String) throws -> [String] {
    var database: OpaquePointer?
    defer { sqlite3_close(database) }
    guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
        throw StoreReadError(message: "Could not open \(path)")
    }
    let tables = try rows(of: "SELECT name FROM sqlite_master WHERE type = 'table'", in: database).flatMap(\.self)
    return try tables.flatMap { try rows(of: "SELECT * FROM \"\($0)\"", in: database).flatMap(\.self) }
}

private func rows(of query: String, in database: OpaquePointer?) throws -> [[String]] {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
        throw StoreReadError(message: "Could not read \(query): \(String(cString: sqlite3_errmsg(database)))")
    }
    var found: [[String]] = []
    var step = sqlite3_step(statement)
    while step == SQLITE_ROW {
        let columns = 0 ..< sqlite3_column_count(statement)
        found.append(columns.compactMap { column in
            guard sqlite3_column_type(statement, column) == SQLITE_TEXT,
                  let text = sqlite3_column_text(statement, column) else { return nil }
            return String(cString: text)
        })
        step = sqlite3_step(statement)
    }
    // A read that stops early, such as on a locked file, must not pass as a shorter table.
    guard step == SQLITE_DONE else {
        throw StoreReadError(message: "Could not read all of \(query): \(String(cString: sqlite3_errmsg(database)))")
    }
    return found
}

/// The bytes of every file of the store `name` in `directory`: the store, its log and its index.
private func storeBytes(_ name: String, in directory: String) throws -> [Data] {
    try FileManager.default.contentsOfDirectory(atPath: directory)
        .filter { $0.hasPrefix(name) }
        .map { try Data(contentsOf: URL(filePath: (directory as NSString).appendingPathComponent($0))) }
}

@Test func `with the sample data and its folders seeded, no text in the synced store is a path`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.path("Store")
        let directoryURL = URL(filePath: directory, directoryHint: .isDirectory)
        let root = temporary.url.appending(path: "sample", directoryHint: .isDirectory)
        let synced = try ModelContext(ModelStore.onDisk(in: directoryURL))
        let local = try ModelContext(ModelStore.localOnDisk(in: directoryURL))
        try SampleData.seed(into: synced, now: sampleNow)
        try SampleData.seedFolders(into: local, projects: synced, root: root)
        #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 5)
        let marker = Data((temporary.path as NSString).lastPathComponent.utf8)
        let syncedPath = (directory as NSString).appendingPathComponent(ModelStore.fileName)
        let localPath = (directory as NSString).appendingPathComponent(ModelStore.localFileName)

        // Both stores stay open, every change saved, until their files are read.
        // A store whose container is let go can be closed later, on another
        // thread, and a read during that close finds the database locked.
        try withExtendedLifetime((synced, local)) {
            let syncedTexts = try storedTexts(at: syncedPath)
            #expect(syncedTexts.contains("Web shop"))
            #expect(syncedTexts.filter { $0.hasPrefix("/") || $0.hasPrefix("~") } == [])
            #expect(try storeBytes(ModelStore.fileName, in: directory).allSatisfy { $0.range(of: marker) == nil })

            // The same reading finds the paths where they belong, in the local store.
            let localTexts = try storedTexts(at: localPath)
            #expect(localTexts.count { $0.hasPrefix("/private/var/") } == 5)
            #expect(try storeBytes(ModelStore.localFileName, in: directory).contains { $0.range(of: marker) != nil })
        }
    }
}

// MARK: - No meeting reaches the synced store

/// Every attribute of `schema` whose name speaks of a title, a subject, a
/// meeting, an event or someone invited to one.
private func meetingAttributes(in schema: Schema) -> [String] {
    let words = ["title", "subject", "summary", "meeting", "event", "attendee", "invite", "participant", "organizer"]
    return schema.entities.flatMap { entity in
        entity.attributes
            .filter { attribute in words.contains { attribute.name.lowercased().contains($0) } }
            .map { "\(entity.name).\($0.name)" }
    }
}

@Test func `no attribute of either store could hold a meeting's title or attendees`() {
    // The two titles the synced store keeps are a linked issue's, from its
    // tracker, and an own task's, which the user typed for it.
    // The three event attributes hold only an event's key: EventKit's identifier
    // and the occurrence's original start. One links a meeting entry to the
    // event it was made from, so the meeting counts as taken. One links a
    // meeting slot to the meeting it counts for a workspace. The last links
    // a "worked anyway" mark to its Out of office entry. A block's room
    // meetings are the keys of the meetings that made room in it, one per
    // line. None holds a title or attendee: the only title a meeting entry
    // keeps is its note, as the owner chose, and slots, parts and time off
    // keep none.
    #expect(meetingAttributes(in: ModelStore.schema).sorted() == [
        "IssueLink.title", "OwnTask.title", "TimeBlock.calendarEventKey", "TimeBlock.roomMeetingKeys",
        "TimeEntry.calendarEventKey", "TimeOff.calendarEventKey",
    ])
    // The local store's three meetings fields say where a calendar's meetings
    // are logged: a mode, a project's identifier and an issue's key. None holds
    // a title or attendee. Any other field named so fails here.
    #expect(meetingAttributes(in: ModelStore.localSchema).sorted() == [
        "CalendarChoice.meetingsIssueKey", "CalendarChoice.meetingsModeRaw", "CalendarChoice.meetingsProjectID",
    ])
    #expect(!ModelStore.schema.entities.contains { entity in
        ["calendar", "meeting", "event", "attendee"].contains { entity.name.lowercased().contains($0) }
    })
}

@Test func `the local store keeps for a calendar only its identifier, count, workspace and meetings issue`() throws {
    let choice = try #require(ModelStore.localSchema.entities.first { $0.name == "CalendarChoice" })

    #expect(Set(choice.attributes.map(\.name)) == [
        "id", "calendarID", "isCounted", "workspaceID", "meetingsModeRaw", "meetingsProjectID", "meetingsIssueKey",
    ])
    #expect(choice.relationships.isEmpty)
}

@Test func `with the sample data, folders and calendar choices seeded, no meeting title is in either store`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.path("Store")
        let directoryURL = URL(filePath: directory, directoryHint: .isDirectory)
        let synced = try ModelContext(ModelStore.onDisk(in: directoryURL))
        let local = try ModelContext(ModelStore.localOnDisk(in: directoryURL))
        try SampleData.seed(into: synced, now: sampleNow)
        let root = temporary.url.appending(path: "sample", directoryHint: .isDirectory)
        try SampleData.seedFolders(into: local, projects: synced, root: root)
        let workspace = try #require(synced.fetch(FetchDescriptor<Workspace>()).first)
        for calendar in SampleData.calendars {
            local.insert(CalendarChoice(calendarID: calendar.id, isCounted: true, workspaceID: workspace.id))
        }
        try local.save()
        let titles = SampleData.meetings(on: sampleNow, in: prague).map(\.title)
        #expect(titles.count == 6)

        // Both stores stay open, every change saved, until their files are read.
        try withExtendedLifetime((synced, local)) {
            for name in [ModelStore.fileName, ModelStore.localFileName] {
                let texts = try storedTexts(at: (directory as NSString).appendingPathComponent(name))
                #expect(texts.filter { titles.contains($0) } == [], "\(name)")
                #expect(try storeBytes(name, in: directory).allSatisfy { bytes in
                    titles.allSatisfy { bytes.range(of: Data($0.utf8)) == nil }
                }, "\(name)")
            }
            // The same reading finds what the local store keeps: each calendar's identifier.
            let localPath = (directory as NSString).appendingPathComponent(ModelStore.localFileName)
            #expect(try Set(storedTexts(at: localPath)).isSuperset(of: SampleData.calendars.map(\.id)))
        }
    }
}

// MARK: - A local store from 0.4.0

/// The local migration plan of v0.2.0 to v0.4.0, which knew only version 1.
private enum ReleasedLocalPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LocalSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

@Test func `a local store from 0.4.0 opens in version 2 with its folders intact, and keeps calendar choices`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)
        let webShop = UUID()
        let dataPlatform = UUID()
        let written = [
            ProjectFolder(projectID: dataPlatform, path: "~/code/globex-data"),
            ProjectFolder(projectID: webShop, path: "~/code/acme-web"),
            ProjectFolder(projectID: webShop, path: "~/code/acme-web-admin"),
        ]
        let writtenIDs = written.map(\.id)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let schema = Schema(versionedSchema: LocalSchemaV1.self)
            let url = directory.appending(path: ModelStore.localFileName)
            let configuration = ModelConfiguration("Local", schema: schema, url: url, cloudKitDatabase: .none)
            let released = try ModelContext(
                ModelContainer(for: schema, migrationPlan: ReleasedLocalPlan.self, configurations: configuration),
            )
            written.forEach(released.insert)
            try released.save()
        }

        do {
            let local = try ModelContext(ModelStore.localOnDisk(in: directory))
            let folders = try local.fetch(FetchDescriptor<ProjectFolder>(sortBy: [SortDescriptor(\.path)]))
            #expect(folders.map(\.id) == [writtenIDs[1], writtenIDs[2], writtenIDs[0]])
            #expect(folders.map(\.path) == ["~/code/acme-web", "~/code/acme-web-admin", "~/code/globex-data"])
            #expect(folders.map(\.projectID) == [webShop, webShop, dataPlatform])
            #expect(try local.fetchCount(FetchDescriptor<CalendarChoice>()) == 0)
            local.insert(CalendarChoice(calendarID: "sample-acme-team", isCounted: true, workspaceID: acmeWorkspace))
            local.insert(CalendarChoice(calendarID: "sample-globex-projects", isCounted: false, workspaceID: nil))
            try local.save()
        }

        let local = try ModelContext(ModelStore.localOnDisk(in: directory))
        let choices = try local.fetch(FetchDescriptor<CalendarChoice>(sortBy: [SortDescriptor(\.calendarID)]))
        #expect(choices.map(\.calendarID) == ["sample-acme-team", "sample-globex-projects"])
        #expect(choices.map(\.isCounted) == [true, false])
        #expect(choices.map(\.workspaceID) == [acmeWorkspace, nil])
        #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 3)
    }
}
