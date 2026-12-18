@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #214: where Accept on a summary row puts the time. A new task is made
// with the title and reference given, and the time is accepted onto its
// identifier. An issue picked goes to that day's Time review, as before. Time
// on an own task never shows in Time review. A proposal accepted or dismissed
// takes the time it held that day with it, so that time is never proposed
// again that day, wherever it would go later.

/// Data platform's "warehouse timeouts" on `fix/GLX-130-warehouse-timeouts`,
/// 0:30 after nine, which proposes 0:45 with no task holding GLX-130.
private func warehouseLog(_ desk: ReviewDesk) -> AgentTimeLog {
    agentLog([summaryStretch(desk.dataPlatform, "warehouse timeouts", branch: "fix/GLX-130-warehouse-timeouts")])
}

// MARK: - Accepting

@Test func `a new task made from Accept takes the title and reference, and the time goes onto its identifier`(
) throws {
    let desk = try ReviewDesk()
    try desk.ownTasks("Write up the warehouse schema", in: desk.dataPlatform)
    var log = warehouseLog(desk)
    let proposal = try desk.proposal("summary:warehouse timeouts", in: log)
    #expect(choiceLines(proposal) == [
        "suggested Write up the warehouse schema", "new warehouse timeouts | GLX-130", "other task",
    ])

    let task = try proposal.acceptIntoNewTask(title: " warehouse timeouts ", reference: "GLX-130", in: desk.context)

    #expect(task.title == "warehouse timeouts")
    #expect(task.reference == "GLX-130")
    #expect(task.state == .open)
    #expect(task.project === desk.dataPlatform)
    #expect(try desk.acceptedLines() == ["\(task.id.uuidString) 45"])
    // The task now holds the branch's number: until Accept closes the proposal, the time would come back on it.
    #expect(try subjectLines(desk.proposed(log)) == ["task warehouse timeouts"])

    // As the app does after Accept, through the session monitor.
    log.close(proposal)

    #expect(try desk.proposed(log).proposals.isEmpty)
}

@Test func `a new task with an empty title is refused, and nothing is made or accepted`() throws {
    let desk = try ReviewDesk()
    desk.dataPlatform.usesOwnTasks = true
    let proposal = try desk.proposal("summary:warehouse timeouts", in: warehouseLog(desk))

    #expect(throws: OwnTaskError.emptyTitle) {
        try proposal.acceptIntoNewTask(title: "  ", reference: "GLX-130", in: desk.context)
    }
    #expect(try desk.context.fetchCount(FetchDescriptor<OwnTask>()) == 0)
    #expect(try desk.acceptedLines().isEmpty)
}

@Test func `accepting onto the suggested task, or another, keys the time by the task's identifier`() throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Write up the warehouse schema", "Tidy the import dashboards", in: desk.dataPlatform)
    let log = agentLog([
        summaryStretch(desk.dataPlatform, "warehouse timeouts"),
        summaryStretch(desk.dataPlatform, "Look into the import", session: "session-b"),
    ])
    let suggested = try desk.proposal("summary:warehouse timeouts", in: log)
    let task = try #require(suggested.choices.lazy.compactMap { choice -> OwnTask? in
        if case let .suggested(task) = choice {
            task
        } else {
            nil
        }
    }.first)

    try suggested.accept(onto: task.issue.key, in: desk.context)
    try desk.proposal("summary:look into the import", in: log).accept(onto: tasks[1].issue.key, in: desk.context)

    #expect(task === tasks[0])
    #expect(try desk.acceptedLines() == ["\(tasks[0].id.uuidString) 45", "\(tasks[1].id.uuidString) 45"].sorted())
}

@Test func `an issue picked from Accept puts the time into that day's Time review`() throws {
    let desk = try ReviewDesk()
    let proposal = try desk.proposal("summary:", in: agentLog([summaryStretch(desk.webShop, nil)]))
    #expect(proposal.acceptStep == .pickIssue)

    try proposal.accept(onto: "ACM-415", in: desk.context)

    #expect(try desk.acceptedLines() == ["ACM-415 45"])
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 0/0 → 45"])
    #expect(try desk.row("ACM-415").proposed == wholeMinutes(45))
}

@Test func `accepting a summary with no place chosen stores nothing`() throws {
    let desk = try ReviewDesk()
    let proposal = try desk.proposal("summary:", in: agentLog([summaryStretch(desk.webShop, nil)]))

    #expect(throws: ProposalError.noPlaceChosen) {
        try proposal.accept(in: desk.context)
    }
    #expect(try desk.acceptedLines().isEmpty)
}

@Test func `time accepted onto an own task never shows in Time review, even in a project whose rows show`() throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Update the footer links", in: desk.webShop)
    let log = agentLog([
        summaryStretch(desk.webShop, "Footer links"),
        summaryStretch(desk.webShop, nil, session: "session-b"),
    ])
    try desk.proposal("summary:footer links", in: log).accept(onto: tasks[0].issue.key, in: desk.context)
    try desk.proposal("summary:", in: log).accept(onto: "ACM-415", in: desk.context)

    #expect(try desk.acceptedLines() == ["ACM-415 45", "\(tasks[0].id.uuidString) 45"].sorted())
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 0/0 → 45"])
    #expect(try desk.review().toSend == wholeMinutes(45))

    // Once the task is gone or own tasks are off, its time still stays out.
    try OwnTaskRoster(context: desk.context).delete(tasks[0])
    desk.webShop.usesOwnTasks = false
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 0/0 → 45"])
}

// MARK: - Dismissing

@Test func `a dismissed summary never comes back that day, wherever its time would go later`() throws {
    let desk = try ReviewDesk()
    var log = agentLog([summaryStretch(desk.webShop, "Fix GLX-130 in the warehouse")])
    let proposal = try desk.proposal("summary:fix glx-130 in the warehouse", in: log)

    log.close(proposal)

    #expect(try desk.proposed(log).proposals.isEmpty)
    // A task that holds its number, then a scope that makes it Jira's, take none of it.
    try desk.ownTasks("Warehouse fixes|GLX-130", in: desk.webShop)
    #expect(try desk.proposed(log).proposals.isEmpty)
    desk.webShop.trackerScope = nil
    #expect(try desk.proposed(log).proposals.isEmpty)
    // The Proposed page stays, with nothing on it, rather than going away.
    #expect(try desk.isOffered(log))
}

@Test func `later work on a dismissed summary that day is not proposed either`() throws {
    let desk = try ReviewDesk()
    var log = agentLog([summaryStretch(desk.webShop, "Fix the checkout redirect")])
    try log.close(desk.proposal("summary:fix the checkout redirect", in: log))

    log.stretches.append(summaryStretch(
        desk.webShop, "fix the checkout redirect", from: 100, to: 130, session: "session-b",
    ))

    #expect(try desk.proposed(log).proposals.isEmpty)
}

@Test func `the same summary on the next day is proposed again`() throws {
    let desk = try ReviewDesk()
    var log = agentLog([summaryStretch(desk.webShop, "Fix the checkout redirect")])
    try log.close(desk.proposal("summary:fix the checkout redirect", in: log))
    let nextDay = 24.0 * 60
    log.stretches.append(summaryStretch(
        desk.webShop, "Fix the checkout redirect", from: nextDay, to: nextDay + 30, session: "session-b",
    ))

    let proposed = try desk.proposed(log, now: at(nextDay + 600))

    #expect(proposalLines(proposed) == ["16 Web shop summary:fix the checkout redirect 30+15=45"])
}

// MARK: - The file and the picker

@Test func `the handled time is saved, read back, pruned with its days, and a file without it loads`() throws {
    let desk = try ReviewDesk()
    desk.dataPlatform.usesOwnTasks = true
    var log = warehouseLog(desk)
    try log.close(desk.proposal("summary:warehouse timeouts", in: log))
    #expect(log.handled.map(\.sessionID) == ["session-a"])

    try withTemporaryFolder { folder in
        try log.save(in: folder.url)
        #expect(AgentTimeLog.load(in: folder.url) == log)

        let older = #"{"stretches":[],"closed":[{"day":0,"projectID":"\#(desk.webShop.id)","issueKey":"ACM-398"}]}"#
        try Data(older.utf8).write(to: folder.url.appending(path: AgentTimeLog.fileName))
        let loaded = AgentTimeLog.load(in: folder.url)
        #expect(loaded.closed.map(\.issueKey) == ["ACM-398"])
        #expect(loaded.handled.isEmpty)
    }

    let dropped = log.dropExpired(at: at(Double(AgentTimeLog.keepingDays + 2) * 24 * 60))
    #expect(dropped)
    #expect(log.handled.isEmpty)
}

@MainActor
@Test func `the picker over own tasks offers no typed key to use, and finds a task by its reference`() async throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks(
        "Retry the nightly import|GLX-101", "Tidy the import dashboards", in: desk.dataPlatform,
    )
    let tracker = try #require(desk.dataPlatform.ownTaskTracker)
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: [],
        tracker: IssuePicker.Tracker(name: "Own tasks", kind: .ownTasks, adapter: .success(tracker)),
        clock: SkippingClock(),
    )

    await picker.loadAssigned()
    picker.text = "GLX-101"
    await picker.search()

    #expect(picker.lines == ["#found", tasks[0].issue.key])
    #expect(!picker.rows.contains {
        if case .use = $0 {
            true
        } else {
            false
        }
    })
}

// MARK: - The pickers Accept opens

@Test func `recent issues for Log to issue are the tracker's alone, and the limit counts only those kept`(
) throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Update the footer links", "Tidy the cart page", in: desk.webShop)
    try desk.entry(0, 10, on: issue412)
    try desk.entry(10, 20, on: tasks[0].issue)
    try desk.entry(20, 30, on: issue415)
    try desk.entry(30, 40, on: tasks[1].issue)
    let footer = tasks[0].issue.key
    let cart = tasks[1].issue.key

    #expect(desk.webShop.recentIssues().map(\.key) == [cart, "ACM-415", footer, "ACM-412"])
    #expect(desk.webShop.recentIssues(limit: 2).map(\.key) == [cart, "ACM-415"])
    #expect(desk.webShop.recentIssues(includingOwnTasks: false).map(\.key) == ["ACM-415", "ACM-412"])
    #expect(desk.webShop.recentIssues(limit: 1, includingOwnTasks: false).map(\.key) == ["ACM-415"])
    #expect(desk.webShop.recentIssues(limit: 2, includingOwnTasks: false).map(\.key) == ["ACM-415", "ACM-412"])
}

/// Data platform's picker over its own tasks "Retry the nightly import" and
/// "Tidy the import dashboards", whose identifiers start with `CAFEF00D` and
/// end in 1 and 2, with the first as an earlier one, once its open tasks are
/// loaded. Returns the tasks' keys too.
@MainActor
private func ownTaskPicker() async throws -> (IssuePicker, [String]) {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Retry the nightly import", "Tidy the import dashboards", in: desk.dataPlatform)
    for (index, task) in tasks.enumerated() {
        task.id = try #require(UUID(uuidString: "CAFEF00D-0000-4000-8000-00000000000\(index + 1)"))
    }
    let tracker = try #require(desk.dataPlatform.ownTaskTracker)
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: [tasks[0].issue],
        tracker: IssuePicker.Tracker(name: "Own tasks", kind: .ownTasks, adapter: .success(tracker)),
        clock: SkippingClock(),
    )
    await picker.loadAssigned()
    return (picker, tasks.map(\.issue.key))
}

@MainActor
@Test(arguments: ["cafe", "F00D", "cafef00d-0000-4000", "000000000002"])
func `the picker over own tasks never matches typed text against a task's identifier`(typed: String) async throws {
    let (picker, keys) = try await ownTaskPicker()
    #expect(picker.lines == ["#earlier", keys[0], "#assigned", keys[1]])

    picker.text = typed
    await picker.search()

    #expect(picker.rows == [.noMatch])
}

@MainActor
@Test func `the picker over own tasks still matches its earlier and open tasks by title`() async throws {
    let (picker, keys) = try await ownTaskPicker()

    picker.text = "IMPORT"
    await picker.search()
    #expect(picker.lines == ["#earlier", keys[0], "#assigned", keys[1]])

    picker.text = "dashboards"
    await picker.search()
    #expect(picker.lines == ["#assigned", keys[1]])
}

@MainActor
@Test(arguments: [true, false])
func `with Jira or no tracker, the earlier and the assigned issues still match a typed key`(hasJira: Bool) async {
    let tracker = hasJira ? SampleIssueTracker(capabilities: [.listMyIssues]) : nil
    let picker = IssuePicker.webShop(earlier: [issue415, SampleData.issues[2]], tracker: tracker)
    await picker.loadAssigned()

    picker.text = "ACM-4"
    await picker.search()

    #expect(picker.lines == ["use ACM-4", "#earlier", "ACM-415"] + (hasJira ? ["#assigned", "ACM-412"] : []))
}

/// Text found only in the identifiers `CAFEF00D-0000-4000-8000-…` of the own
/// tasks below, never in their titles, which nobody would type.
private let identifierOnly = ["4", "-", "cafe", "F00D"]

@MainActor
@Test(arguments: zip(identifierOnly, [
    ["#earlier", "ACM-415", "#assigned", "ACM-412"],
    ["#earlier", "ACM-415", "#assigned", "ACM-412", "ACM-398"],
    ["no match"],
    ["no match"],
]))
func `a Jira picker's recent own task matches by its title alone, while the issues still match by key`(
    typed: String, lines: [String],
) async throws {
    let desk = try ReviewDesk()
    let footer = try #require(desk.ownTasks("Update the footer links", in: desk.webShop).first)
    footer.id = try #require(UUID(uuidString: "CAFEF00D-0000-4000-8000-000000000001"))
    let picker = IssuePicker.webShop(
        earlier: [footer.issue, issue415], tracker: SampleIssueTracker(capabilities: [.listMyIssues]),
    )
    await picker.loadAssigned()

    picker.text = typed
    #expect(picker.lines == lines)

    picker.text = "footer"
    #expect(picker.lines == ["#earlier", footer.issue.key])

    picker.text = "ACM-4"
    #expect(picker.lines == ["use ACM-4", "#earlier", "ACM-415", "#assigned", "ACM-412"])
}

@MainActor
@Test(arguments: zip(identifierOnly, [["#earlier", "ACM-412"], ["#earlier", "ACM-412"], ["no match"], ["no match"]]))
func `the entry form's picker with no tracker matches recent own tasks by title alone, and a typed key by key`(
    typed: String, lines: [String],
) throws {
    let desk = try ReviewDesk()
    let tasks = try desk.ownTasks("Retry the nightly import", "Tidy the import dashboards", in: desk.dataPlatform)
    for (index, task) in tasks.enumerated() {
        task.id = try #require(UUID(uuidString: "CAFEF00D-0000-4000-8000-00000000000\(index + 1)"))
    }
    let typedKey = try #require(IssuePicker.typedIssue("ACM-412"))
    for (start, issue) in [(0.0, tasks[0].issue), (10, typedKey), (20, tasks[1].issue)] {
        let entry = try insert(
            desk.context, desk.dataPlatform.workspace, at(start), at(start + 10), project: desk.dataPlatform,
        )
        try entry.link(fitting: issue)
    }
    try desk.context.save()
    let earlier = desk.dataPlatform.recentIssues()
    #expect(earlier.map(\.key) == [tasks[1].issue.key, "ACM-412", tasks[0].issue.key])
    // As the entry form opens it for a project without a tracker.
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: earlier, tracker: nil, clock: SkippingClock(),
    )

    picker.text = typed
    #expect(picker.lines == lines)

    picker.text = "import"
    #expect(picker.lines == ["#earlier", tasks[1].issue.key, tasks[0].issue.key])

    picker.text = "ACM-4"
    #expect(picker.lines == ["use ACM-4", "#earlier", "ACM-412"])
}
