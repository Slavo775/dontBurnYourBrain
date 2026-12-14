@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

private let now = Date(timeIntervalSince1970: 1_768_466_490)

private func seeded() throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    return context
}

// MARK: - The launch argument

@Test(arguments: ["YES", "yes", "Yes", "true", "TRUE", "1"])
func `the sample data is turned on by yes, true or 1 in any case`(raw: String) {
    #expect(SampleData.isRequested(by: raw))
}

@Test(arguments: [
    nil, "", "NO", "no", "0", "false", "y", " YES", "YES ", "YESS", "11", "on",
    String(repeating: "YES", count: 10000),
])
func `the sample data stays off without the argument or with any other value`(raw: String?) {
    #expect(!SampleData.isRequested(by: raw))
}

// MARK: - The seeded set

@Test func `the sample set holds three workspaces, five projects, three blocks and five entries`() throws {
    let context = try seeded()

    #expect(try context.fetchCount(FetchDescriptor<Workspace>()) == 3)
    #expect(try context.fetchCount(FetchDescriptor<Project>()) == 5)
    #expect(try context.fetchCount(FetchDescriptor<TimeBlock>()) == 3)
    #expect(try context.fetchCount(FetchDescriptor<TimeEntry>()) == 5)
}

@Test func `the sample set uses only Acme, Globex and Personal`() throws {
    let context = try seeded()
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))

    #expect(workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
    #expect(workspaces.map(\.color) == [.teal, .indigo, .ochre])
    #expect(workspaces.map(\.breaksCount) == [true, true, false])
    #expect(workspaces.map { $0.projects?.count } == [2, 1, 2])
}

@Test func `the sample set has an untracked project with nothing assigned to it`() throws {
    let projects = try seeded().fetch(FetchDescriptor<Project>())
    let untracked = projects.filter { !$0.isTimeTracked }

    #expect(untracked.map(\.name) == ["Reading"])
    #expect(untracked.first?.workspace?.name == "Personal")
    #expect(untracked.first?.blocks ?? [] == [])
    #expect(untracked.first?.entries ?? [] == [])
}

@Test func `every sample block and entry names a tracked project of its own workspace, or none`() throws {
    let context = try seeded()
    let blocks = try context.fetch(FetchDescriptor<TimeBlock>())
    let entries = try context.fetch(FetchDescriptor<TimeEntry>())

    for block in blocks {
        let project = try #require(block.project)
        #expect(throws: Never.self) { try project.checkAssignable(to: block.workspace) }
    }
    for entry in entries {
        #expect(entry.workspace != nil)
        if let project = entry.project {
            #expect(throws: Never.self) { try project.checkAssignable(to: entry.workspace) }
        }
    }
}

@Test func `the sample entries are all finished before now and cover every kind and source`() throws {
    let entries = try seeded().fetch(FetchDescriptor<TimeEntry>())

    for entry in entries {
        let end = try #require(entry.end)
        #expect(entry.start < end)
        #expect(end <= now)
    }
    #expect(Set(entries.map(\.kind)) == Set(TimeEntryKind.allCases))
    #expect(Set(entries.map(\.source)) == Set(TimeEntrySource.allCases))
}

@Test func `the sample blocks are one done before now and two planned after it`() throws {
    let blocks = try seeded().fetch(FetchDescriptor<TimeBlock>(sortBy: [SortDescriptor(\.plannedStart)]))

    #expect(blocks.map(\.state) == [.done, .planned, .planned])
    #expect(blocks[0].plannedStart < now)
    #expect(blocks.dropFirst().allSatisfy { $0.plannedStart > now })
    #expect(blocks[0].entries?.count == 3)
    #expect(!blocks.contains { $0.state == .running })
}

@Test func `the sample set follows the time it is given`() throws {
    let later = now.addingTimeInterval(86400)
    let first = try seeded().fetch(FetchDescriptor<TimeEntry>()).map(\.start).sorted()
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: later)
    let second = try context.fetch(FetchDescriptor<TimeEntry>()).map(\.start).sorted()

    #expect(second == first.map { $0.addingTimeInterval(86400) })
}

// MARK: - The sample tracker

@Test func `the sample set has two tracker accounts, Jira on Web shop and Trello on Side project`() throws {
    let context = try seeded()
    let accounts = try context.fetch(FetchDescriptor<TrackerAccount>(sortBy: [SortDescriptor(\.displayName)]))
    let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.name)]))

    #expect(accounts.map(\.displayName) == ["Acme Jira", "Personal Trello"])
    let acme = try #require(accounts.first)
    let trello = try #require(accounts.last)
    #expect(acme.kind == .jira)
    #expect(acme.baseAddress == "https://acme.example")
    #expect(acme.projects?.map(\.name) == ["Web shop"])
    #expect(trello.kind == .trello)
    #expect(trello.baseAddress == TrelloTracker.defaultAddress)
    #expect(trello.projects?.map(\.name) == ["Side project"])
    // Each keeps its own Keychain item name, as any account does, though the sample data writes none.
    #expect(Set(accounts.map(\.keychainItemID)).count == 2)
    // Each is served by its kind's sample tracker: only the Jira one keeps time.
    #expect(accounts.map { SampleData.tracker(for: $0.kind).capabilities.contains(.keepTime) } == [true, false])
    #expect(projects.map(\.name) == ["Data platform", "Mobile app", "Reading", "Side project", "Web shop"])
    #expect(projects.map { $0.trackerAccount?.id } == [nil, nil, nil, trello.id, acme.id])
    #expect(projects.map(\.trackerScope) == [nil, nil, nil, "5a0000000000000000000b01", "ACM"])
    #expect(SampleData.trelloBoards.first { $0.id == "5a0000000000000000000b01" }?.name == "Side project")
    #expect(projects.map { $0.trackerAccount == nil ? nil : $0.workspace?.name } == [
        nil, nil, nil, "Personal", "Acme",
    ])
}

@Test func `the sample links are on the done Acme block and its two work entries, from the Acme account`() throws {
    let context = try seeded()
    let account = try #require(context.fetch(FetchDescriptor<TrackerAccount>()).first { $0.displayName == "Acme Jira" })
    let sampleBlocks = try context.fetch(FetchDescriptor<TimeBlock>(sortBy: [SortDescriptor(\.plannedStart)]))
    let sampleEntries = try context.fetch(FetchDescriptor<TimeEntry>(sortBy: [SortDescriptor(\.start)]))

    #expect(try context.fetchCount(FetchDescriptor<IssueLink>()) == 3)
    #expect(sampleBlocks.map { $0.issueLink?.key } == ["ACM-412", nil, nil])
    #expect(sampleBlocks[0].state == .done)
    #expect(sampleBlocks[0].workspace?.name == "Acme")
    // Earliest first: the manual entry a day before, work, the break, more work, the meeting.
    #expect(sampleEntries.map { $0.issueLink?.key } == [nil, "ACM-412", nil, "ACM-415", nil])
    #expect(sampleEntries[1].block === sampleBlocks[0])
    #expect(sampleEntries[3].block === sampleBlocks[0])
    let links = try context.fetch(FetchDescriptor<IssueLink>())
    #expect(links.allSatisfy { $0.trackerAccount === account })
    #expect(Set(links.map(\.issue)) == Set(SampleData.issues.prefix(2)))
    for link in links {
        let owner = link.block?.project ?? link.entry?.project
        #expect(owner?.name == "Web shop")
        #expect(throws: Never.self) { try IssueLink.checkLinkable(link.issue, from: link.trackerAccount, for: owner) }
    }
}

@Test func `the sample history links each Web shop, Mobile app and Data platform entry, and adds no account`() throws {
    let context = try seeded()
    let sample = try context.fetch(FetchDescriptor<TimeEntry>())

    try SampleData.seedHistory(into: context, now: now, calendar: prague)

    let history = try context.fetch(FetchDescriptor<TimeEntry>()).filter { entry in !sample.contains { $0 === entry } }
    let keys = ["Web shop": "ACM-412", "Mobile app": "ACM-413", "Data platform": "GLX-88"]
    let linked = history.filter { $0.issueLink != nil }
    try #require(Set(linked.compactMap(\.project?.name)) == Set(keys.keys))
    for entry in history {
        #expect(entry.issueLink?.key == entry.project.flatMap { keys[$0.name] })
    }
    // Web shop's from Acme's Jira, the others typed by hand.
    #expect(linked.allSatisfy { $0.issueLink?.trackerAccount === $0.project?.trackerAccount })
    #expect(try context.fetchCount(FetchDescriptor<IssueLink>()) == 3 + linked.count)
    #expect(try context.fetchCount(FetchDescriptor<TrackerAccount>()) == 2)
}

// MARK: - The sample folders

/// The sample set in memory with its folders below `root`, in a local store in memory.
private func sampleFolders(root: URL) throws -> (projects: [Project], folders: [ProjectFolder]) {
    let synced = try seeded()
    let local = try ModelContext(ModelStore.localInMemory())
    try SampleData.seedFolders(into: local, projects: synced, root: root)
    return try (synced.fetch(FetchDescriptor<Project>()), local.fetch(FetchDescriptor<ProjectFolder>()))
}

@Test func `every sample folder is made below the root it is given`() throws {
    try withTemporaryFolder { temporary in
        let root = FolderPath.resolved(temporary.path)

        let (_, folders) = try sampleFolders(root: temporary.url)

        #expect(folders.count == 5)
        for folder in folders {
            #expect(FolderPath.path(folder.path, isInside: root))
            #expect(FileManager.default.fileExists(atPath: folder.path))
        }
    }
}

@Test func `the sample folders hold the nested pair, and Reading has none`() throws {
    try withTemporaryFolder { temporary in
        let root = FolderPath.resolved(temporary.path)

        let (projects, folders) = try sampleFolders(root: temporary.url)

        let names = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0.name) })
        let byProject = Dictionary(grouping: folders) { names[$0.projectID] ?? "?" }
            .mapValues { $0.map { String($0.path.dropFirst(root.count)) }.sorted() }
        #expect(byProject == [
            "Web shop": ["/code/acme-web"],
            "Mobile app": ["/code/acme-mobile", "/code/acme-web/mobile"],
            "Data platform": ["/code/globex-data"],
            "Side project": ["/code/side-project"],
        ])
        let holder = { ProjectFolders.project(holdingResolved: root + $0, folders: folders, projects: projects)?.name }
        #expect(holder("/code/acme-web/mobile/ios") == "Mobile app")
        #expect(holder("/code/acme-web/src") == "Web shop")
    }
}

@Test func `seeding the sample folders twice adds nothing the second time`() throws {
    try withTemporaryFolder { temporary in
        let synced = try seeded()
        let local = try ModelContext(ModelStore.localInMemory())

        try SampleData.seedFolders(into: local, projects: synced, root: temporary.url)
        try SampleData.seedFolders(into: local, projects: synced, root: temporary.url)

        #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 5)
    }
}

@Test func `other folders can be seeded, and nothing is made for a project that is not there`() throws {
    try withTemporaryFolder { temporary in
        let synced = try seeded()
        let local = try ModelContext(ModelStore.localInMemory())

        try SampleData.seedFolders(
            ["Reading": ["code/reading-notes"], "Not a project": ["code/nowhere"]],
            into: local, projects: synced, root: temporary.url,
        )

        let reading = try #require(synced.fetch(FetchDescriptor<Project>()).first { $0.name == "Reading" })
        let folders = try local.fetch(FetchDescriptor<ProjectFolder>())
        #expect(folders.map(\.projectID) == [reading.id])
        #expect(folders.map(\.path) == [FolderPath.resolved(temporary.path) + "/code/reading-notes"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: temporary.path("code")) == ["reading-notes"])
    }
}

@Test(arguments: SessionScenario.allCases)
func `a scenario's folders come on top of the sample folders, for Reading alone, and only with sessions`(
    scenario: SessionScenario,
) throws {
    try withTemporaryFolder { temporary in
        let synced = try seeded()
        let local = try ModelContext(ModelStore.localInMemory())
        for folders in [SampleData.folders, scenario.folders] {
            try SampleData.seedFolders(folders, into: local, projects: synced, root: temporary.url)
        }

        let added: [String: [String]] = scenario == .list || scenario == .many
            ? ["Reading": ["code/reading-notes"]]
            : [:]
        #expect(scenario.folders == added)
        #expect(try local.fetchCount(FetchDescriptor<ProjectFolder>()) == 5 + added.count)
        #expect(SampleData.folders["Reading"] == nil)
    }
}

// MARK: - Stored values

@Test func `stored values keep the names the schema promises`() {
    #expect(WorkspaceColor.allCases.map(\.rawValue) == ["a", "b", "c", "d", "e", "f"])
    #expect(TimeBlockState.allCases.map(\.rawValue) == ["planned", "running", "done", "cancelled", "hidden"])
    #expect(TimeEntryKind.allCases.map(\.rawValue) == ["work", "break", "meeting"])
    #expect(TimeEntrySource.allCases.map(\.rawValue) == ["timer", "manual", "calendar"])
}

@Test func `an unknown stored value reads as the first case`() {
    let workspace = Workspace(name: "Acme", color: .slate)
    let block = TimeBlock(workspace: workspace, plannedStart: now, plannedMinutes: 60, state: .done)
    let entry = TimeEntry(workspace: workspace, start: now, end: nil, kind: .meeting, source: .calendar)

    workspace.colorKey = "z"
    block.stateRaw = ""
    entry.kindRaw = "nap"
    entry.sourceRaw = "Timer"

    #expect(workspace.color == .teal)
    #expect(block.state == .planned)
    #expect(entry.kind == .work)
    #expect(entry.source == .timer)
}

@Test func `setting a typed value stores its raw value`() {
    let workspace = Workspace(name: "Acme", color: .teal)
    let block = TimeBlock(workspace: workspace, plannedStart: now, plannedMinutes: 60)
    let entry = TimeEntry(workspace: workspace, start: now, end: nil)

    workspace.color = .raspberry
    block.state = .cancelled
    entry.kind = .break
    entry.source = .manual

    #expect(workspace.colorKey == "d")
    #expect(block.stateRaw == "cancelled")
    #expect(entry.kindRaw == "break")
    #expect(entry.sourceRaw == "manual")
}
