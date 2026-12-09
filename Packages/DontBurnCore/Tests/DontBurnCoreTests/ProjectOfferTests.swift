@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// 2026-01-15 08:41:30 UTC, the sample data's now.
private let sampleNow = Date(timeIntervalSince1970: 1_768_466_490)

/// An in-memory store with the sample set: Acme, Globex and Personal with their history.
private func sampleContext() throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: sampleNow)
    return context
}

private func workspace(_ name: String, in context: ModelContext) throws -> Workspace {
    try #require(context.fetch(FetchDescriptor<Workspace>()).first { $0.name == name })
}

private func project(_ name: String, in context: ModelContext) throws -> Project {
    try #require(context.fetch(FetchDescriptor<Project>()).first { $0.name == name })
}

/// The names of the projects a custom block of the workspace named `name` offers.
private func offered(_ name: String, in context: ModelContext) throws -> [String] {
    try ProjectRoster.offered(in: workspace(name, in: context)).map(\.name)
}

@Test func `the sample data offers each workspace its tracked projects in their order`() throws {
    let context = try sampleContext()

    #expect(try offered("Acme", in: context) == ["Web shop", "Mobile app"])
    #expect(try offered("Globex", in: context) == ["Data platform"])
    #expect(try offered("Personal", in: context) == ["Side project"])
}

@Test func `a project whose time is not tracked is never offered, and is offered once it is tracked`() throws {
    let context = try sampleContext()
    try project("Mobile app", in: context).isTimeTracked = false
    try project("Reading", in: context).isTimeTracked = true
    try context.save()

    #expect(try offered("Acme", in: context) == ["Web shop"])
    #expect(try offered("Personal", in: context) == ["Side project", "Reading"])
}

@Test func `an archived project is not offered, and a restored one comes back last`() throws {
    let context = try sampleContext()
    let roster = ProjectRoster(context: context)
    let webShop = try project("Web shop", in: context)

    try roster.archive(webShop)
    #expect(try offered("Acme", in: context) == ["Mobile app"])

    try roster.restore(webShop)
    #expect(try offered("Acme", in: context) == ["Mobile app", "Web shop"])
}

@Test func `the offer follows the order set in Settings, new projects last`() throws {
    let context = try sampleContext()
    let roster = ProjectRoster(context: context)
    let acme = try workspace("Acme", in: context)
    try roster.create(baseName: "Checkout", in: acme)
    #expect(try offered("Acme", in: context) == ["Web shop", "Mobile app", "Checkout"])

    try roster.move(in: acme, fromOffsets: [2], toOffset: 0)

    #expect(try offered("Acme", in: context) == ["Checkout", "Web shop", "Mobile app"])
}

@Test func `a workspace with no project, or only untracked or archived ones, offers none`() throws {
    let context = try sampleContext()
    let roster = ProjectRoster(context: context)
    let fresh = Workspace(name: "New workspace", color: .slate, sortOrder: 3)
    context.insert(fresh)
    try roster.archive(project("Side project", in: context))
    try project("Data platform", in: context).isTimeTracked = false
    try context.save()

    #expect(ProjectRoster.offered(in: fresh).isEmpty)
    #expect(try offered("Personal", in: context).isEmpty)
    #expect(try offered("Globex", in: context).isEmpty)
    #expect(try offered("Acme", in: context) == ["Web shop", "Mobile app"])
}

@Test func `a workspace is never offered another workspace's projects`() throws {
    let context = try sampleContext()
    let roster = ProjectRoster(context: context)
    try roster.create(baseName: "Checkout", in: workspace("Globex", in: context))

    for name in ["Acme", "Globex", "Personal"] {
        let own = try workspace(name, in: context)
        #expect(ProjectRoster.offered(in: own).allSatisfy { $0.workspace?.id == own.id })
    }
    #expect(try offered("Globex", in: context) == ["Data platform", "Checkout"])
    #expect(try !offered("Acme", in: context).contains("Checkout"))
}

@Test func `a block started with an offered project names it, with its entries; with none, nothing`() throws {
    let context = try sampleContext()
    let engine = TimerEngine(context: context)
    let acme = try workspace("Acme", in: context)
    let mobileApp = try #require(ProjectRoster.offered(in: acme).last)
    let start = sampleNow.addingTimeInterval(60)

    try engine.start(acme, minutes: 30, project: mobileApp, rhythm: .none, at: start)
    let named = try #require(context.fetch(FetchDescriptor<TimeBlock>()).first { $0.plannedStart == start })
    #expect(named.project === mobileApp)
    #expect(named.entries?.isEmpty == false)
    #expect(named.entries?.allSatisfy { $0.project === mobileApp } == true)

    let later = start.addingTimeInterval(600)
    try engine.start(acme, minutes: 30, project: nil, rhythm: .none, at: later)
    let plain = try #require(context.fetch(FetchDescriptor<TimeBlock>()).first { $0.plannedStart == later })
    #expect(plain.project == nil)
    #expect(plain.entries?.allSatisfy { $0.project == nil } == true)
}
