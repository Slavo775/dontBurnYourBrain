@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// MARK: - In a store

@Test func `a link set on a block and an entry already in the store is saved with both sides`() throws {
    let stored = try StoredLinks()

    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    let links = try stored.storedLinks()
    #expect(links.map(\.key) == ["ACM-412", "ACM-415"])
    #expect(links.map { $0.block?.id } == [stored.block.id, nil])
    #expect(links.map { $0.entry?.id } == [nil, stored.entry.id])
    #expect(links.map { $0.trackerAccount?.displayName } == ["Acme Jira", "Acme Jira"])
    #expect(links.map(\.webAddress) == [
        "https://acme.example/browse/ACM-412", "https://acme.example/browse/ACM-415",
    ])
    #expect(stored.setup.acmeJira.issueLinks?.count == 2)
}

@Test func `linking another issue in the store updates the saved link in place`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.context.save()
    let id = try #require(stored.storedLinks().first?.id)

    try stored.block.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    let links = try stored.storedLinks()
    #expect(links.map(\.id) == [id])
    #expect(links.map(\.key) == ["ACM-415"])
}

@Test func `clearing a link in the store deletes it`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    try stored.block.link(nil)
    try stored.entry.link(nil)
    try stored.context.save()

    #expect(try stored.storedLinks().isEmpty)
    #expect(stored.block.issueLink == nil)
    #expect(stored.entry.issueLink == nil)
}

@Test func `a refused issue in the store leaves the saved link as it was`() throws {
    let stored = try StoredLinks()
    try stored.entry.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.context.save()

    #expect(throws: IssueLinkError.notFromProjectTracker) {
        try stored.entry.link(stored.setup.glx88, from: stored.setup.globexJira)
    }
    try stored.context.save()

    let links = try stored.storedLinks()
    #expect(links.map(\.key) == ["ACM-412"])
    #expect(links.map { $0.trackerAccount?.displayName } == ["Acme Jira"])
}

// MARK: - Delete rules

private func modelCount<Model: PersistentModel>(_: Model.Type, in context: ModelContext) throws -> Int {
    try context.fetchCount(FetchDescriptor<Model>())
}

@Test func `deleting a block deletes its link and keeps the entry's`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    stored.context.delete(stored.block)
    try stored.context.save()

    #expect(try stored.storedLinks().map(\.key) == ["ACM-415"])
    #expect(try modelCount(TimeEntry.self, in: stored.context) == 1)
    #expect(try modelCount(TrackerAccount.self, in: stored.context) == 2)
}

@Test func `deleting an entry deletes its link and keeps the block's`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    stored.context.delete(stored.entry)
    try stored.context.save()

    #expect(try stored.storedLinks().map(\.key) == ["ACM-412"])
    #expect(try modelCount(TimeBlock.self, in: stored.context) == 1)
}

@Test func `deleting a workspace deletes its blocks, entries and their links`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    stored.context.delete(stored.setup.acme)
    try stored.context.save()

    #expect(try stored.storedLinks().isEmpty)
    #expect(try modelCount(TrackerAccount.self, in: stored.context) == 2)
}

@Test func `deleting a tracker account keeps its links, projects, blocks and entries and clears the account`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.entry.link(stored.setup.acm415, from: stored.setup.acmeJira)
    try stored.context.save()

    stored.context.delete(stored.setup.acmeJira)
    try stored.context.save()

    let reader = ModelContext(stored.container)
    #expect(try modelCount(TrackerAccount.self, in: reader) == 1)
    #expect(try modelCount(Project.self, in: reader) == 2)
    #expect(try modelCount(TimeBlock.self, in: reader) == 1)
    #expect(try modelCount(TimeEntry.self, in: reader) == 1)
    let webShop = try #require(reader.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
    #expect(webShop.trackerAccount == nil)
    #expect(webShop.trackerScope == "ACM")
    let links = try stored.storedLinks()
    #expect(links.map(\.key) == ["ACM-412", "ACM-415"])
    #expect(links.allSatisfy { $0.trackerAccount == nil })
    // The history stays readable: each link keeps its snapshot and its owner.
    #expect(links.map(\.title) == [stored.setup.acm412.title, stored.setup.acm415.title])
    #expect(links.map(\.trackerKind) == [.jira, .jira])
    #expect(links.map { $0.block?.id } == [stored.block.id, nil])
    #expect(links.map { $0.entry?.id } == [nil, stored.entry.id])
}

@Test func `deleting a project keeps the links of its blocks and entries`() throws {
    let stored = try StoredLinks()
    try stored.block.link(stored.setup.acm412, from: stored.setup.acmeJira)
    try stored.context.save()

    stored.context.delete(stored.setup.webShop)
    try stored.context.save()

    #expect(try stored.storedLinks().map(\.key) == ["ACM-412"])
    #expect(stored.block.project == nil)
    let account = try #require(ModelContext(stored.container).fetch(FetchDescriptor<TrackerAccount>()).first {
        $0.displayName == "Acme Jira"
    })
    #expect(account.projects ?? [] == [])
    #expect(account.issueLinks?.map(\.key) == ["ACM-412"])
}
