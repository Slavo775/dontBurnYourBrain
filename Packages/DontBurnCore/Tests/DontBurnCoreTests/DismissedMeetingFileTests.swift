@testable import DontBurnCore
import Foundation
import Testing

// Card #206: the meetings he dismissed in Proposed live in `AgentTime.json`,
// by key with the day Proposed listed each on, on this Mac only, and go with
// the window as closed proposals do. A file 0.5.1 wrote, which has no such
// field, still reads with its stretches and closed proposals. Each test that
// writes works in a temporary folder that is removed afterwards.

private let webShop = UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F") ?? UUID()

/// Midnight of Thursday 15 January 2026 in Prague, the day of ``nine``.
private let fifteenth = prague.startOfDay(for: nine)

/// `AgentTime.json` as 0.5.1 wrote it, with `JSONEncoder`'s defaults: one cut
/// stretch on ACM-412 from nine to 45 minutes later and one closed proposal
/// of ACM-398 that day, dates as seconds since 2001, and no dismissed meetings.
private let file051 = """
{"stretches":[{"sessionID":"session-a","projectID":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","issueKey":"ACM-412",\
"start":790160400,"end":790163100,"isCut":true,"isOpen":false}],\
"closed":[{"day":790124400,"projectID":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F","issueKey":"ACM-398"}]}
"""

@Test func `a 0.5.1 file without dismissed meetings loads with its stretches and closed proposals`() throws {
    try withTemporaryFolder { folder in
        try Data(file051.utf8).write(to: folder.url.appending(path: AgentTimeLog.fileName))

        let loaded = AgentTimeLog.load(in: folder.url)

        #expect(loaded.stretches == [workStretch(webShop, "ACM-412", nine, at(45), isCut: true)])
        #expect(loaded.closed == [ProposalID(day: fifteenth, projectID: webShop, issueKey: "ACM-398")])
        #expect(loaded.dismissedMeetings.isEmpty)
        #expect(loaded != AgentTimeLog())
    }
}

@Test func `a log with dismissed meetings is saved and read back with each meeting's day`() throws {
    try withTemporaryFolder { folder in
        var log = try JSONDecoder().decode(AgentTimeLog.self, from: Data(file051.utf8))
        log.dismissMeeting("sample-acme-weekly 1768206600", on: fifteenth)
        log.dismissMeeting("globex-planning", on: fifteenth.addingTimeInterval(-24 * 3600))
        try log.save(in: folder.url)

        let loaded = AgentTimeLog.load(in: folder.url)

        #expect(loaded == log)
        #expect(loaded.dismissedMeetings == [
            "sample-acme-weekly 1768206600": fifteenth,
            "globex-planning": fifteenth.addingTimeInterval(-24 * 3600),
        ])
        #expect(loaded.stretches.count == 1)
        #expect(loaded.closed.count == 1)
    }
}

@Test func `dismissing a meeting again keeps one mark, with the later day`() {
    var log = AgentTimeLog()
    log.dismissMeeting("review", on: fifteenth)
    log.dismissMeeting("review", on: fifteenth.addingTimeInterval(24 * 3600))

    #expect(log.dismissedMeetings == ["review": fifteenth.addingTimeInterval(24 * 3600)])
}

@Test func `a dismissed meeting is kept until 15 days after its day began, then goes`() {
    let fifteenDays = TimeInterval((AgentTimeLog.keepingDays + 1) * 24 * 60 * 60)
    var log = AgentTimeLog()
    log.dismissMeeting("review", on: fifteenth)
    log.dismissMeeting("later", on: fifteenth.addingTimeInterval(24 * 3600))

    let droppedEarly = log.dropExpired(at: fifteenth.addingTimeInterval(fifteenDays - 1))
    #expect(!droppedEarly)
    #expect(log.dismissedMeetings.count == 2)

    let dropped = log.dropExpired(at: fifteenth.addingTimeInterval(fifteenDays))
    #expect(dropped)
    #expect(log.dismissedMeetings == ["later": fifteenth.addingTimeInterval(24 * 3600)])
}

@Test func `a hook event drops old dismissed meetings too`() {
    let fifteenDays = TimeInterval((AgentTimeLog.keepingDays + 1) * 24 * 60 * 60)
    var log = AgentTimeLog()
    log.dismissMeeting("review", on: fifteenth)
    let event = HookEvent(issue: nil, sessionID: "none", processID: 1)

    let changed = log.record(event, sessions: [], at: fifteenth.addingTimeInterval(fifteenDays)) { _ in nil }
    #expect(changed)
    #expect(log.dismissedMeetings.isEmpty)
}

@Test(arguments: [
    #"{"stretches":[],"closed":[],"dismissedMeetings":3}"#,
    #"{"stretches":[],"closed":[],"dismissedMeetings":{"review":"yesterday"}}"#,
    #"{"closed":[],"dismissedMeetings":{}}"#,
])
func `a file whose dismissed meetings or older fields cannot be read gives an empty log`(contents: String) throws {
    try withTemporaryFolder { folder in
        try Data(contents.utf8).write(to: folder.url.appending(path: AgentTimeLog.fileName))

        #expect(AgentTimeLog.load(in: folder.url) == AgentTimeLog())
    }
}
