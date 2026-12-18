@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #214: agent time without an issue is proposed under its summary. A
// ticket number in the summary or the branch leads it to the project's Jira
// issue, or to the own task whose reference holds it, and otherwise stays part
// of the summary. Accept on a summary row offers the open task most like it,
// a new task, another task and, with Jira, an issue. The desk is card #110's:
// Web shop on Acme's Jira with the scope ACM, Mobile app and Data platform
// with no tracker, Reading not tracked, Side project on Trello.

/// A finished stretch of session `session` without an issue in `project`,
/// from `start` to `end` minutes after nine, with `summary` and `branch`.
func summaryStretch(
    _ project: Project, _ summary: String?, branch: String? = nil, from start: Double = 0, to end: Double = 30,
    session: String = "session-a",
) -> WorkStretch {
    WorkStretch(
        sessionID: session, projectID: project.id, issueKey: nil, issueTitle: nil, summary: summary, branch: branch,
        start: at(start), end: at(end), isOpen: false,
    )
}

extension ReviewDesk {
    /// Makes `project` use own tasks, and adds the open tasks `titles` to it,
    /// each with its reference after a `|`, if any.
    @discardableResult
    func ownTasks(_ titles: String..., in project: Project) throws -> [OwnTask] {
        project.usesOwnTasks = true
        return try titles.map { line in
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            return try OwnTaskRoster(context: context).create(
                title: parts[0], reference: parts.count > 1 ? parts[1] : "", in: project,
            )
        }
    }
}

/// What each proposal is on: `issue KEY`, `task Title`, or `summary text
/// number`, with `-` for no summary or no number.
func subjectLines(_ proposed: ProposedTime) -> [String] {
    proposed.proposals.map { proposal in
        switch proposal.subject {
        case .issue: "issue \(proposal.issueKey)"
        case let .task(task): "task \(task.title)"
        case let .summary(summary, number): "summary \(summary ?? "-") \(number?.text ?? "-")"
        }
    }
}

/// What Accept offers on `proposal`, in order.
func choiceLines(_ proposal: ProposedTime.Proposal) -> [String] {
    proposal.choices.map { choice in
        switch choice {
        case let .suggested(task): "suggested \(task.title)"
        case let .newTask(title, reference): "new \(title) | \(reference)"
        case .otherTask: "other task"
        case .issue: "issue"
        }
    }
}

// MARK: - Finding the number

@Test(arguments: zip(
    [
        ("Fix GLX-130 in the warehouse", nil), ("fix acm-412 on the payment page", nil), ("Look at #123 first", nil),
        (nil, "fix/GLX-130-warehouse-timeouts"), (nil, "fix/123-login"), (nil, "fix/123_login"), (nil, "123"),
        ("warehouse timeouts", "fix/GLX-130-warehouse-timeouts"),
        ("Fix ACM-412 first", "fix/GLX-130-warehouse-timeouts"),
        ("ACM-412, then GLX-130", nil),
    ] as [(String?, String?)],
    ["GLX-130", "ACM-412", "#123", "GLX-130", "#123", "#123", "#123", "GLX-130", "ACM-412", "ACM-412"],
))
func `the number is read from the summary, then the branch, in capitals, the first one in each`(
    texts: (summary: String?, branch: String?), number: String,
) {
    #expect(TicketNumber.found(summary: texts.summary, branch: texts.branch)?.text == number)
}

@Test(arguments: [
    ("Tidy the dashboards", "feature/checkout"),
    ("Fix ACM-412x", nil),
    ("Fix the v#123", nil),
    ("Fix the 123 tests", nil),
    (nil, "fix/login-redirect"),
    (nil, nil),
] as [(String?, String?)])
func `no number is found without a key or #123 on its own, and a bare number counts only in a branch`(
    summary: String?, branch: String?,
) {
    #expect(TicketNumber.found(summary: summary, branch: branch) == nil)
}

@Test(arguments: [
    (TicketNumber.key("GLX-130"), "GLX-130", true),
    (.key("GLX-130"), "glx-130", true),
    (.key("GLX-130"), "https://globex.example/browse/GLX-130", true),
    (.key("GLX-130"), "GLX-1300", false),
    (.key("GLX-130"), "XGLX-130", false),
    (.number("123"), "#123", true),
    (.number("123"), "https://example.com/issues/123", true),
    (.number("123"), "GLX-123", false),
    (.number("123"), "1234", false),
])
func `a reference holds the number only as a word of its own, in any case`(
    number: TicketNumber, reference: String, isHeld: Bool,
) {
    #expect(number.isHeld(by: reference) == isHeld)
}

@Test func `a key is Jira's when its letters are the project's scope in any case, or there is no scope`() throws {
    let desk = try ReviewDesk()
    let webShop = desk.webShop
    func isJira(_ number: TicketNumber) -> Bool {
        number.isTrackerKey(of: webShop, keepsTime: sampleKeepsTime)
    }

    #expect(isJira(.key("ACM-436")))
    #expect(!isJira(.key("GLX-130")))
    #expect(!isJira(.number("436")))
    webShop.trackerScope = "acm"
    #expect(isJira(.key("ACM-436")))
    webShop.trackerScope = nil
    #expect(isJira(.key("GLX-130")))
    webShop.trackerScope = ""
    #expect(isJira(.key("GLX-130")))
    // Trello keeps no time, and Mobile app has no tracker.
    #expect(!TicketNumber.key("ACM-436").isTrackerKey(of: desk.sideProject, keepsTime: sampleKeepsTime))
    #expect(!TicketNumber.key("ACM-436").isTrackerKey(of: desk.issues.mobileApp, keepsTime: sampleKeepsTime))
}

// MARK: - Where the time goes

@Test func `a Jira key in the project's scope puts the time onto that issue, beside the issue's own time`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-436", at(0), at(30)),
        summaryStretch(desk.webShop, "Payment timeouts", branch: "fix/ACM-436-timeouts", from: 40, to: 70),
    ])

    let proposed = try desk.proposed(log)

    #expect(proposalLines(proposed) == ["15 Web shop ACM-436 60+15=75"])
    #expect(subjectLines(proposed) == ["issue ACM-436"])
    #expect(proposed.proposals.first?.acceptStep == .store)
}

@Test func `a number that belongs nowhere stays part of the summary, and without a summary it is the name`() throws {
    let desk = try ReviewDesk()
    desk.sideProject.usesOwnTasks = true
    let log = agentLog([
        summaryStretch(desk.webShop, "Fix GLX-130 in the warehouse"),
        summaryStretch(desk.webShop, "Look at #123 first", session: "session-b"),
        summaryStretch(desk.sideProject, nil, branch: "fix/ACM-412-redirect", session: "session-c"),
    ])

    let proposed = try desk.proposed(log)

    #expect(proposed.proposals.map(\.issueKey) == [
        "summary:fix glx-130 in the warehouse", "summary:look at #123 first", "summary:acm-412",
    ])
    #expect(subjectLines(proposed) == [
        "summary Fix GLX-130 in the warehouse GLX-130", "summary Look at #123 first #123", "summary ACM-412 ACM-412",
    ])
    // Side project's Trello keeps no time, so nothing offers an issue there.
    #expect(proposed.proposals.last.map(choiceLines) == ["new ACM-412 | ACM-412", "other task"])
}

@Test func `with own tasks the number leads to the task whose reference holds it, the open ones first`() throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks(
        "A retry that failed|GLX-101", "Retry the nightly import|https://globex.example/browse/GLX-101",
        "Write up the warehouse schema|GLX-1010", in: desk.dataPlatform,
    )
    try OwnTaskRoster(context: desk.context).mark(tasks[0], as: .done)
    let log = agentLog([
        summaryStretch(desk.dataPlatform, "import retries", branch: "feat/GLX-101-import-retries"),
    ])

    let proposed = try desk.proposed(log)

    #expect(subjectLines(proposed) == ["task Retry the nightly import"])
    #expect(proposed.proposals.map(\.issueKey) == [tasks[1].issue.key])
    #expect(proposed.proposals.first?.choices.isEmpty == true)
    #expect(proposed.proposals.first?.acceptStep == .store)
}

@Test func `of two open tasks with the reference the first by title takes the time, and Jira's key goes first`(
) throws {
    let desk = try ReviewDesk()
    try desk.ownTasks("Write the runbook|GLX-101", "Retry the nightly import|GLX-101", in: desk.dataPlatform)
    try desk.ownTasks("Timeouts on slow networks|ACM-436", in: desk.webShop)
    let log = agentLog([
        summaryStretch(desk.dataPlatform, nil, branch: "feat/GLX-101-import-retries"),
        summaryStretch(desk.webShop, nil, branch: "fix/ACM-436-timeouts", session: "session-b"),
    ])

    #expect(try subjectLines(desk.proposed(log)) == ["issue ACM-436", "task Retry the nightly import"])
}

@Test func `one summary row per day, compared trimmed and in any case, and one row for time under none`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        summaryStretch(desk.webShop, "Fix the checkout  redirect"),
        summaryStretch(desk.webShop, " fix the Checkout redirect ", from: 40, to: 70, session: "session-b"),
        summaryStretch(desk.webShop, nil, session: "session-c"),
        summaryStretch(desk.webShop, "   ", from: 40, to: 70, session: "session-d"),
        workStretch(desk.webShop.id, "ACM-412", at(100), at(130)),
    ])

    let proposed = try desk.proposed(log)

    #expect(proposalLines(proposed) == [
        "15 Web shop ACM-412 30+15=45",
        "15 Web shop summary:fix the checkout redirect 60+15=75",
        "15 Web shop summary: 60+15=75",
    ])
    // The latest stretch writes the summary, its spaces collapsed.
    #expect(subjectLines(proposed).dropFirst() == ["summary fix the Checkout redirect -", "summary - -"])
}

@Test func `a project whose time is not tracked, or that keeps no time without an issue, gets no summary rows`(
) throws {
    let desk = try ReviewDesk()
    desk.issues.reading.usesOwnTasks = true
    let log = agentLog([
        summaryStretch(desk.issues.reading, "Read the release notes"),
        summaryStretch(desk.issues.mobileApp, "Fix the blurry icon", session: "session-b"),
        summaryStretch(desk.sideProject, "Plan the garden", session: "session-c"),
        summaryStretch(desk.dataPlatform, "Tidy the dashboards", session: "session-d"),
    ])

    #expect(try desk.proposed(log).proposals.isEmpty)
    #expect(try !desk.isOffered(log))

    // Own tasks make Data platform keep that time, with no tracker at all.
    desk.dataPlatform.usesOwnTasks = true
    #expect(try subjectLines(desk.proposed(log)) == ["summary Tidy the dashboards -"])
    #expect(try desk.isOffered(log))
}

// MARK: - The suggestion

@Test func `the suggested task is the open one sharing the most words with the summary, in any case and accents`(
) throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks(
        "Tidy the import dashboards", "Retry the nightly import", "Write up the warehouse schema",
        "Update the café menüs", in: desk.dataPlatform,
    )
    let project = desk.dataPlatform

    #expect(project.ownTask(like: "Tidy the dashboards' import filters") === tasks[0])
    #expect(project.ownTask(like: "WAREHOUSE timeouts") === tasks[2])
    #expect(project.ownTask(like: "update cafe menus") === tasks[3])
}

@Test func `of two tasks with similar titles the closer one is suggested, and a tie goes to the first by title`(
) throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks(
        "Write up the warehouse schema", "Warehouse timeouts runbook", "Zoom the dashboards", "Archive the dashboards",
        in: desk.dataPlatform,
    )

    #expect(desk.dataPlatform.ownTask(like: "warehouse timeouts") === tasks[1])
    #expect(desk.dataPlatform.ownTask(like: "dashboards") === tasks[3])
}

@Test func `nothing is suggested without a shared word of four letters, nor a task that is done`() throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Fix the bug", "Tidy the import dashboards", in: desk.dataPlatform)
    try OwnTaskRoster(context: desk.context).mark(tasks[1], as: .done)

    #expect(desk.dataPlatform.ownTask(like: "Fix the bug") == nil)
    #expect(desk.dataPlatform.ownTask(like: "Tidy the dashboards") == nil)
    #expect(desk.dataPlatform.ownTask(like: "Something else entirely") == nil)
}

// MARK: - What Accept offers

@Test func `a summary's Accept offers the suggested task, a new task with summary and number, another task, an issue`(
) throws {
    let desk = try ReviewDesk()
    try desk.ownTasks("Update the footer links", in: desk.webShop)
    let log = agentLog([summaryStretch(desk.webShop, "Footer links for GLX-130")])

    let proposal = try #require(try desk.proposed(log).proposals.first)

    #expect(choiceLines(proposal) == [
        "suggested Update the footer links", "new Footer links for GLX-130 | GLX-130", "other task", "issue",
    ])
    #expect(proposal.acceptStep == .ask)
}

@Test func `with Jira and no own tasks Accept opens the issue picker at once, and without Jira it offers no issue`(
) throws {
    let desk = try ReviewDesk()
    try desk.ownTasks("Tidy the import dashboards", in: desk.dataPlatform)
    let log = agentLog([
        summaryStretch(desk.webShop, nil),
        summaryStretch(desk.dataPlatform, "Tidy the dashboards", session: "session-b"),
    ])

    let proposals = try desk.proposed(log).proposals

    #expect(proposals.map(choiceLines) == [
        ["issue"], ["suggested Tidy the import dashboards", "new Tidy the dashboards | ", "other task"],
    ])
    #expect(proposals.map(\.acceptStep) == [.pickIssue, .ask])
}
