@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110's desk: card #109's, with Personal's Side project on a Trello
// account, which keeps no time, and Globex's Data platform with no tracker.

/// Whether the sample adapter of `account`'s kind keeps time, as the app asks
/// an account's adapter: Acme's Jira does, Trello does not.
func sampleKeepsTime(_ account: TrackerAccount) -> Bool {
    SampleData.tracker(for: account.kind).capabilities.contains(.keepTime)
}

/// Each row as `Project key tracked/breaks → toTracker`, in minutes, with `-`
/// for no issue and ` out` when he left it out.
func reviewLines(_ review: TimeReview) -> [String] {
    review.rows.map { row in
        let numbers = "\(Int(row.time.tracked / 60))/\(Int(row.time.breaks / 60)) → \(Int(row.toTracker / 60))"
        return "\(row.project.name) \(row.issue?.key ?? "-") \(numbers)\(row.isLeftOut ? " out" : "")"
    }
}

/// `minutes` as seconds.
func wholeMinutes(_ value: Int) -> TimeInterval {
    TimeInterval(value * 60)
}

struct ReviewDesk {
    let issues: IssueDesk
    let trello = TrackerAccount(
        kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Personal Trello",
    )
    let sideProject: Project
    let dataPlatform: Project

    init() throws {
        issues = try IssueDesk()
        sideProject = Project(name: "Side project", workspace: issues.desk.personal)
        sideProject.trackerAccount = trello
        dataPlatform = Project(name: "Data platform", workspace: issues.desk.globex)
        let models: [any PersistentModel] = [trello, sideProject, dataPlatform]
        for model in models {
            issues.context.insert(model)
        }
        try issues.context.save()
    }

    var context: ModelContext {
        issues.context
    }

    var acme: Workspace {
        issues.desk.acme
    }

    var webShop: Project {
        issues.webShop
    }

    /// The review of the day of `day`, nine unless said, read at `now` in Prague.
    func review(day: Date = nine, now: Date = at(600)) throws -> TimeReview {
        try TimeReview(day: day, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    }

    /// The row of `key`, or of no issue with `nil`, in the review of `day` read at `now`.
    func row(_ key: String?, day: Date = nine, now: Date = at(600)) throws -> TimeReview.Row {
        try #require(try review(day: day, now: now).rows.first { $0.issue?.key == key })
    }

    /// A finished Web shop entry from `start` to `end` minutes after nine, of `kind`, naming `issue`.
    @discardableResult
    func entry(
        _ start: Double, _ end: Double, on issue: DontBurnCore.Issue?, kind: TimeEntryKind = .work,
    ) throws -> TimeEntry {
        let entry = try insert(context, acme, at(start), at(end), kind: kind, project: webShop)
        try entry.link(fitting: issue)
        try context.save()
        return entry
    }

    /// How many stored changes the review holds.
    func changeCount() throws -> Int {
        try context.fetchCount(FetchDescriptor<ReviewChange>())
    }
}
