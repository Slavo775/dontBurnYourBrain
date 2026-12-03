@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #109's desk: Acme's Web shop on Acme's Jira, Mobile app with no
// tracker, and Personal's Reading, whose time is not tracked. Keys are the
// sample ones.

/// `ACM-412` in Acme's Jira, with its title and address.
let issue412 = SampleData.issues[0]
/// `ACM-415` in Acme's Jira.
let issue415 = SampleData.issues[1]
/// `ACM-398` in Acme's Jira.
let issue398 = SampleData.issues[2]
/// A key typed by hand, with no tracker and no title.
let typed413 = DontBurnCore.Issue(trackerKind: nil, key: "ACM-413", title: "")
/// A card of the sample Trello board, of another tracker kind than Web shop's.
let card31 = DontBurnCore.Issue(trackerKind: .trello, key: "#31", title: "Plan the side project")

struct IssueDesk {
    let desk: Desk
    let jira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let webShop: Project
    let mobileApp: Project
    let reading: Project

    init() throws {
        desk = try Desk()
        webShop = Project(name: "Web shop", workspace: desk.acme)
        webShop.trackerAccount = jira
        webShop.trackerScope = "ACM"
        mobileApp = Project(name: "Mobile app", workspace: desk.acme, sortOrder: 1)
        reading = Project(name: "Reading", workspace: desk.personal, isTimeTracked: false)
        let models: [any PersistentModel] = [jira, webShop, mobileApp, reading]
        for model in models {
            desk.context.insert(model)
        }
        try desk.context.save()
    }

    var engine: TimerEngine {
        desk.engine
    }

    var context: ModelContext {
        desk.context
    }

    /// Starts Web shop's block of 60 minutes `minutes` after nine, on `issue`.
    func startWebShop(on issue: DontBurnCore.Issue? = issue412, minutes: Double = 0) throws {
        try engine.start(desk.acme, minutes: 60, project: webShop, issue: issue, at: at(minutes))
    }

    /// The running block.
    func block() throws -> TimeBlock {
        try #require(try engine.runningBlock())
    }

    /// Takes Web shop's time out of tracking, as Settings does.
    func untrackWebShop() throws {
        webShop.isTimeTracked = false
        try context.save()
    }

    /// A finished Web shop entry from `start` to `end` minutes after nine, naming `issue` as Web shop takes it.
    @discardableResult
    func webShopEntry(_ start: Double, _ end: Double, on issue: DontBurnCore.Issue?) throws -> TimeEntry {
        let entry = try insert(context, desk.acme, at(start), at(end), project: webShop)
        try entry.link(fitting: issue)
        try context.save()
        return entry
    }
}

/// The entries, earliest first, each as `kind start–end key`: minutes after
/// nine, `…` for a running end, and `-` for no issue.
func entryLines(_ context: ModelContext) throws -> [String] {
    func minutes(_ date: Date) -> String {
        String(format: "%g", date.timeIntervalSince(nine) / 60)
    }
    return try entries(context).map { entry in
        "\(entry.kind) \(minutes(entry.start))–\(entry.end.map(minutes) ?? "…") \(entry.issueLink?.key ?? "-")"
    }
}

/// How many issue links the store holds, so a link taken off is seen gone.
func linkCount(_ context: ModelContext) throws -> Int {
    try context.fetchCount(FetchDescriptor<IssueLink>())
}
