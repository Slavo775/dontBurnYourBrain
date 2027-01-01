@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #111: what was sent survives closing and reopening the store. The
// sample tracker keeps worklogs only when it keeps time.

@Test func `what was sent survives closing and reopening the store`() throws {
    try withTemporaryFolder { folder in
        let day = prague.startOfDay(for: nine)
        let ids = (project: UUID(), account: UUID())
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let sent = WorklogPush(day: day, projectID: ids.project, issueKey: "ACM-412", trackerAccountID: ids.account)
            sent.worklogID = "20003"
            sent.trackedSeconds = 2580
            sent.sentSeconds = 2700
            sent.sentComment = "Checkout, \"the redirect\"\nfixed"
            sent.sentStart = nine
            sent.sentAt = sentTime
            let lost = WorklogPush(day: day, projectID: ids.project, issueKey: "ACM-436", trackerAccountID: ids.account)
            lost.isOutcomeUnknown = true
            lost.failure = .noAnswer
            context.insert(sent)
            context.insert(lost)
            try context.save()
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(sortBy: [SortDescriptor(\.issueKey)]))
        #expect(pushes.map(\.issueKey) == ["ACM-412", "ACM-436"])
        let sent = try #require(pushes.first)
        #expect(sent.day == day)
        #expect(sent.projectID == ids.project)
        #expect(sent.trackerAccountID == ids.account)
        #expect(sent.worklogID == "20003")
        #expect(sent.trackedSeconds == 2580)
        #expect(sent.sentSeconds == 2700)
        #expect(sent.sentComment == "Checkout, \"the redirect\"\nfixed")
        #expect(sent.sentStart == nine)
        #expect(sent.sentAt == sentTime)
        #expect(!sent.isOutcomeUnknown)
        #expect(sent.failure == nil)
        let lost = try #require(pushes.last)
        #expect(lost.worklogID == nil)
        #expect(lost.isOutcomeUnknown)
        #expect(lost.failure == .noAnswer)
    }
}

@Test func `a stored reason the app no longer knows reads as an answer it can't read`() {
    let push = WorklogPush(day: nine, projectID: UUID(), issueKey: "ACM-412", trackerAccountID: UUID())
    push.failureRaw = "rateLimitedForever"

    #expect(push.failure == .unexpectedResponse)
    push.failure = nil
    #expect(push.failureRaw == nil)
}

@Test(arguments: [
    (IssueTrackerError.notFound as any Error, WorklogFailure.unknownIssue),
    (IssueTrackerError.signInRefused, .signInRefused), (TrackerAccountError.signInMissing, .signInMissing),
    (TrackerAccountError.invalidSiteAddress, .signInMissing), (TrackerAccountError.siteMismatch, .siteMismatch),
    (IssueTrackerError.noPermission, .noPermission),
    (IssueTrackerError.unreachable, .unreachable), (IssueTrackerError.busy, .busy),
    (IssueTrackerError.noAnswer, .noAnswer), (CancellationError(), .noAnswer),
    (SecretStoreError.keychain(errSecUserCanceled), .keychainRefused),
    (SecretStoreError.keychain(errSecAuthFailed), .keychainRefused),
    (IssueTrackerError.unexpectedResponse, .unexpectedResponse),
    (IssueTrackerError.scopeNotVisible, .unexpectedResponse),
    (URLError(.timedOut), .unexpectedResponse),
] as [(any Error, WorklogFailure)])
func `each error is kept on its row as the reason it failed`(error: any Error, reason: WorklogFailure) {
    #expect(WorklogFailure(error) == reason)
}

// MARK: - The sample tracker's worklogs

private let keptWorklogs = ["ACM-415": [Worklog(id: "20001", seconds: 3600, comment: "Currency fix")]]

@Test func `the sample tracker adds, reads, changes and removes worklogs, numbered from 30001`() async throws {
    let tracker = SampleIssueTracker(others: SampleData.otherIssues, worklogs: keptWorklogs)
    let draft = WorklogDraft(seconds: 2700, start: nine, timeZone: prague.timeZone, comment: "Checkout")

    let first = try await tracker.addWorklog(draft, to: "acm-412")
    let second = try await tracker.addWorklog(draft, to: "ACM-436")

    #expect(first == Worklog(id: "30001", seconds: 2700, comment: "Checkout"))
    #expect(second.id == "30002")
    #expect(try await tracker.worklog("30001", on: "ACM-412") == first)
    #expect(try await tracker.worklog("20001", on: "ACM-415")?.comment == "Currency fix")
    #expect(try await tracker.worklog(matching: draft, on: "ACM-412") == first)
    let later = WorklogDraft(seconds: 2700, start: at(1), timeZone: prague.timeZone, comment: "Checkout")
    #expect(try await tracker.worklog(matching: later, on: "ACM-412") == nil)

    let changed = try await tracker.updateWorklog("30001", on: "ACM-412", seconds: 3600, comment: "")
    #expect(changed == Worklog(id: "30001", seconds: 3600, comment: ""))
    #expect(try await tracker.worklog("30001", on: "ACM-412") == changed)

    try await tracker.removeWorklog("30001", from: "ACM-412")
    #expect(try await tracker.worklog("30001", on: "ACM-412") == nil)
    await #expect(throws: IssueTrackerError.notFound) { try await tracker.removeWorklog("30001", from: "ACM-412") }
    await #expect(throws: IssueTrackerError.notFound) {
        try await tracker.updateWorklog("30001", on: "ACM-412", seconds: 60, comment: "")
    }
    await #expect(throws: IssueTrackerError.notFound) { try await tracker.addWorklog(draft, to: "ACM-999") }
}

@Test func `copies of a sample tracker share its worklogs, and a new one starts over`() async throws {
    let tracker = SampleIssueTracker(worklogs: keptWorklogs)
    let copy = tracker
    let draft = WorklogDraft(seconds: 60, start: nine, timeZone: prague.timeZone, comment: "")

    _ = try await copy.addWorklog(draft, to: "ACM-412")

    #expect(try await tracker.worklog("30001", on: "ACM-412") != nil)
    #expect(try await SampleIssueTracker(worklogs: keptWorklogs).worklog("30001", on: "ACM-412") == nil)
}

@Test func `a sample tracker that keeps no time refuses every worklog call`() async {
    let tracker = SampleIssueTracker(
        capabilities: Set(TrackerCapability.allCases).subtracting([.keepTime]), worklogs: keptWorklogs,
    )
    let draft = WorklogDraft(seconds: 60, start: nine, timeZone: prague.timeZone, comment: "")
    let unsupported = IssueTrackerError.unsupported(.keepTime)

    await #expect(throws: unsupported) { try await tracker.addWorklog(draft, to: "ACM-412") }
    await #expect(throws: unsupported) {
        try await tracker.updateWorklog("20001", on: "ACM-415", seconds: 60, comment: "")
    }
    await #expect(throws: unsupported) { try await tracker.removeWorklog("20001", from: "ACM-415") }
    await #expect(throws: unsupported) { try await tracker.worklog("20001", on: "ACM-415") }
    await #expect(throws: unsupported) { try await tracker.worklog(matching: draft, on: "ACM-415") }
}

@Test func `the sample Trello keeps no time, and the sample Jira starts with what the sample day sent`() async throws {
    #expect(!SampleData.tracker(for: .trello).capabilities.contains(.keepTime))
    let jira = SampleData.tracker(for: .jira)
    let currency = Worklog(id: "20001", seconds: 3600, comment: "Currency fix")
    #expect(try await jira.worklog("20001", on: "ACM-415") == currency)
    #expect(try await jira.worklog("20002", on: "ACM-398") == Worklog(id: "20002", seconds: 1800, comment: ""))
}

// MARK: - The sample review day

@MainActor
@Test func `the sample review day holds each state, and the sample Jira agrees with what was sent`() async throws {
    // Thursday, so two days back is the seeded Tuesday alone.
    let now = local(12, 3, 14)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: context, now: now, calendar: prague)
    let review = try TimeReview(day: local(12, 1), in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)

    #expect(stateLines(review) == [
        "ACM-398 changed(trackerSeconds: 1800) update", "ACM-412 toSend add", "ACM-415 sent -",
        "ACM-436 failed(unreachable) add", "- noIssue -",
    ])

    let jira = SampleData.tracker(for: .jira)
    let steps = try await WorklogSender(context: context, timeZone: prague.timeZone) { _ in jira }.prepare(review)
    #expect(steps.map(\.issueKey) == ["ACM-398", "ACM-412", "ACM-436"])
    #expect(steps.map(\.action) == [.update, .add, .add])
    #expect(steps.allSatisfy { $0.trackerHas == nil })
}
