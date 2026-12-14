@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// A block or an entry, so every rule is proven for both.
protocol IssueOwner: AnyObject {
    var issueLink: IssueLink? { get }
    func link(_ issue: DontBurnCore.Issue?, from account: TrackerAccount?) throws(IssueLinkError)
    func link(fitting issue: DontBurnCore.Issue?) throws(IssueLinkError)
    func assign(_ project: Project?) throws(ProjectAssignmentError)
}

extension TimeBlock: IssueOwner {}
extension TimeEntry: IssueOwner {}

enum IssueOwnerKind: CaseIterable, CustomTestStringConvertible {
    case block, entry

    var testDescription: String {
        switch self {
        case .block: "block"
        case .entry: "entry"
        }
    }
}

/// Acme with Web shop on Acme Jira, Mobile app with no tracker, and another
/// account, Globex Jira, that no Acme project uses.
struct IssueLinkSetup {
    let acme = Workspace(name: "Acme", color: .teal)
    let acmeJira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let globexJira = TrackerAccount(kind: .jira, baseAddress: "https://globex.example", displayName: "Globex Jira")
    let webShop: Project
    let mobileApp: Project

    let acm412 = SampleData.issues[0]
    let acm415 = SampleData.issues[1]
    let glx88 = DontBurnCore.Issue(
        trackerKind: .jira, key: "GLX-88", title: "Nightly import skips empty rows",
        webAddress: URL(string: "https://globex.example/browse/GLX-88"),
    )
    let typed = DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: "Typed by hand")
    let typedToo = DontBurnCore.Issue(trackerKind: nil, key: "Release checklist", title: "Release checklist")

    init() {
        webShop = Project(name: "Web shop", workspace: acme)
        webShop.trackerAccount = acmeJira
        webShop.trackerScope = "ACM"
        mobileApp = Project(name: "Mobile app", workspace: acme, sortOrder: 1)
    }

    /// A new block or entry in Acme, naming `project`.
    func owner(_ kind: IssueOwnerKind, on project: Project?) throws -> any IssueOwner {
        let owner: any IssueOwner = switch kind {
        case .block: TimeBlock(workspace: acme, plannedStart: nine, plannedMinutes: 60)
        case .entry: TimeEntry(workspace: acme, start: nine, end: nil)
        }
        try owner.assign(project)
        return owner
    }
}

/// An in-memory store holding Acme, its projects and accounts, one block and one entry of the block.
struct StoredLinks {
    let container: ModelContainer
    let context: ModelContext
    let setup = IssueLinkSetup()
    let block: TimeBlock
    let entry: TimeEntry

    init() throws {
        container = try ModelStore.inMemory()
        context = ModelContext(container)
        block = TimeBlock(workspace: setup.acme, plannedStart: nine, plannedMinutes: 60, state: .done)
        try block.assign(setup.webShop)
        entry = TimeEntry(workspace: setup.acme, start: nine, end: nine.addingTimeInterval(1800), block: block)
        try entry.assign(setup.webShop)
        let models: [any PersistentModel] = [
            setup.acme, setup.acmeJira, setup.globexJira, setup.webShop, setup.mobileApp, block, entry,
        ]
        for model in models {
            context.insert(model)
        }
        try context.save()
    }

    /// The links in the store, read through a new context, as after a restart.
    func storedLinks() throws -> [IssueLink] {
        try ModelContext(container).fetch(FetchDescriptor<IssueLink>(sortBy: [SortDescriptor(\.key)]))
    }
}
