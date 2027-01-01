#if DEBUG
import Foundation
import SwiftData

public extension SampleData {
    /// The worklogs Acme's sample Jira holds from the start, by issue key,
    /// which ``seedWorklogs(into:now:calendar:)`` says were sent. The Jira
    /// stand-in, `scripts/jira-stand-in/serve`, starts with the same.
    static let sentWorklogs = [
        "ACM-415": [Worklog(id: "20001", seconds: 3600, comment: "Currency fix")],
        "ACM-398": [Worklog(id: "20002", seconds: 1800, comment: "")],
    ]

    /// Adds to the review day of ``seedReview(into:now:calendar:)``, two days
    /// before the day of `now`, what was sent of it, so its rows show each
    /// state at once.
    ///
    /// It adds Web shop time from 12:00 in `calendar`: 0:40 on `ACM-398`,
    /// then 0:20 on `ACM-436`, both from Acme's Jira. With Acme's step of 15
    /// minutes the rows then read: `ACM-398` 0:40 going as 0:45, changed
    /// since 0:30 was sent; `ACM-412` to send, as ``seedReview(into:now:calendar:)``
    /// says; `ACM-415` 0:53 going as 1:00 with the comment "Currency fix",
    /// sent as it is; `ACM-436` 0:20 going as 0:15, whose add failed because
    /// the tracker could not be reached; and the 0:23 without an issue. So
    /// the day's tracked time and what it sends are each 1:00 more than that
    /// function says.
    ///
    /// Call it after ``seedReview(into:now:calendar:)``. Nothing the sample
    /// set or its history adds lies on that day between 12:00 and 13:00, at
    /// any `now`.
    static func seedWorklogs(into context: ModelContext, now: Date, calendar: Calendar) throws {
        guard let webShop = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.name == "Web shop" }),
              let account = webShop.trackerAccount,
              let day = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now)),
              let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day),
              let evening = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day),
              // ACM-415's time starts after 1:31 on ACM-412 from 16:00.
              let currencyStart = calendar.date(bySettingHour: 17, minute: 31, second: 0, of: day)
        else { return }
        var start = noon
        // Adds `minutes` of work on `issue` right after the entry before.
        func add(_ minutes: Int, _ issue: Issue) throws {
            let end = start.addingTimeInterval(TimeInterval(minutes * 60))
            let entry = TimeEntry(workspace: webShop.workspace, start: start, end: end)
            try entry.assign(webShop)
            try entry.link(issue, from: account)
            context.insert(entry)
            start = end
        }
        try add(40, issues[2])
        try add(20, otherIssues[0])

        let change = ReviewChange(day: day, projectID: webShop.id, issueKey: issues[1].key)
        change.comment = "Currency fix"
        context.insert(change)
        // Adds a push of `key`: `sent` from its start, or an add that failed.
        func push(_ key: String, sent: (worklog: Worklog, start: Date)?, trackedMinutes: Int) {
            let push = WorklogPush(day: day, projectID: webShop.id, issueKey: key, trackerAccountID: account.id)
            if let sent {
                push.worklogID = sent.worklog.id
                push.sentSeconds = sent.worklog.seconds
                push.sentComment = sent.worklog.comment
                push.sentStart = sent.start
                push.sentAt = evening
                push.trackedSeconds = trackedMinutes * 60
            } else {
                push.failure = .unreachable
            }
            context.insert(push)
        }
        let (currency, checklist) = (issues[1].key, issues[2].key)
        push(currency, sent: sentWorklogs[currency]?.first.map { ($0, currencyStart) }, trackedMinutes: 53)
        push(checklist, sent: sentWorklogs[checklist]?.first.map { ($0, noon) }, trackedMinutes: 30)
        push(otherIssues[0].key, sent: nil, trackedMinutes: 0)
        try context.save()
    }
}
#endif
