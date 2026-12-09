@testable import DontBurnCore
import Foundation
import Testing

/// What `command` does in `state`, with a planned break of 10 minutes due
/// and 15 minutes as the last break length used.
private func outcome(_ command: BarCommand, in state: TimerState, due: Int? = 10, last: Int = 15) -> BarResult {
    command.result(in: state, dueBreakMinutes: due, lastBreakMinutes: last)
}

/// Checks `command` in every state against `expected`, so a state added
/// later fails here until it is given a row.
private func expect(
    _ command: BarCommand, _ expected: [TimerState: BarResult], sourceLocation: SourceLocation = #_sourceLocation,
) {
    for state in TimerState.allCases {
        #expect(outcome(command, in: state) == expected[state], "\(state)", sourceLocation: sourceLocation)
    }
}

@Test func `pause pauses a block or its break, resumes a paused one, and says why with no block`() {
    expect(.pause, [
        .working: BarResult(.pause),
        .paused: BarResult(.resume),
        .onBreak: BarResult(.pause),
        .idleBreak: BarResult(.pause, refusal: .noBlock),
        .idle: BarResult(.pause, refusal: .nothingRunning),
    ])
}

@Test func `resume works only while paused`() {
    expect(.resume, [
        .working: BarResult(.resume, refusal: .notPaused),
        .paused: BarResult(.resume),
        .onBreak: BarResult(.resume, refusal: .notPaused),
        .idleBreak: BarResult(.resume, refusal: .notPaused),
        .idle: BarResult(.resume, refusal: .nothingRunning),
    ])
}

@Test func `end ends any block and is refused with no block`() {
    expect(.end, [
        .working: BarResult(.endBlock),
        .paused: BarResult(.endBlock),
        .onBreak: BarResult(.endBlock),
        .idleBreak: BarResult(.endBlock, refusal: .noBlock),
        .idle: BarResult(.endBlock, refusal: .nothingRunning),
    ])
}

@Test func `plus 15 extends a block or any break and is refused with nothing running`() {
    expect(.extend, [
        .working: BarResult(.extend),
        .paused: BarResult(.extend),
        .onBreak: BarResult(.extend),
        .idleBreak: BarResult(.extend),
        .idle: BarResult(.extend, refusal: .nothingRunning),
    ])
}

@Test func `break with no length starts the due break, ends a running one, and does nothing while paused`() {
    expect(.takeBreak(minutes: nil), [
        .working: BarResult(.plannedBreak(minutes: 10)),
        .paused: BarResult(.startBreak(minutes: 15), refusal: .paused),
        .onBreak: BarResult(.endBreak),
        .idleBreak: BarResult(.endBreak),
        .idle: BarResult(.startBreak(minutes: 15)),
    ])
}

@Test func `break with no length and no break due starts one of the last length used`() {
    #expect(outcome(.takeBreak(minutes: nil), in: .working, due: nil, last: 30) == BarResult(.startBreak(minutes: 30)))
    #expect(outcome(.takeBreak(minutes: nil), in: .idle, due: nil, last: 5) == BarResult(.startBreak(minutes: 5)))
}

@Test func `break with a length starts that break unless paused or on a break`() {
    expect(.takeBreak(minutes: 10), [
        .working: BarResult(.startBreak(minutes: 10)),
        .paused: BarResult(.startBreak(minutes: 10), refusal: .paused),
        .onBreak: BarResult(.startBreak(minutes: 10), refusal: .onBreak),
        .idleBreak: BarResult(.startBreak(minutes: 10), refusal: .onBreak),
        .idle: BarResult(.startBreak(minutes: 10)),
    ])
}

@Test func `a typed break length wins over the due break`() {
    #expect(outcome(.takeBreak(minutes: 5), in: .working, due: 10) == BarResult(.startBreak(minutes: 5)))
}

@Test func `a break with nothing running is at most a day long, and inside a block it may be longer`() {
    #expect(outcome(.takeBreak(minutes: 1440), in: .idle) == BarResult(.startBreak(minutes: 1440)))
    #expect(outcome(.takeBreak(minutes: 1441), in: .idle) == BarResult(.startBreak(minutes: 1441), refusal: .tooLong))
    #expect(outcome(.takeBreak(minutes: 1441), in: .working) == BarResult(.startBreak(minutes: 1441)))
    // Paused says why first, and the length is not what is wrong.
    #expect(outcome(.takeBreak(minutes: 1441), in: .paused) == BarResult(.startBreak(minutes: 1441), refusal: .paused))
}

@Test func `a start up to a day is never refused and takes the workspace's default length when none is typed`() throws {
    let desk = try Desk()
    let (acme, globex, personal) = (desk.acme, desk.globex, desk.personal)
    for state in TimerState.allCases {
        #expect(outcome(.start(acme, minutes: nil), in: state) == BarResult(.start(acme, minutes: 60)))
        #expect(outcome(.start(personal, minutes: nil), in: state) == BarResult(.start(personal, minutes: 25)))
        #expect(outcome(.start(globex, minutes: 90), in: state) == BarResult(.start(globex, minutes: 90)))
    }
}

@Test func `a typed start longer than a day is refused, and a default length is never refused`() throws {
    let desk = try Desk()
    let acme = desk.acme
    acme.defaultBlockMinutes = 2000
    for state in TimerState.allCases {
        #expect(outcome(.start(acme, minutes: 1440), in: state) == BarResult(.start(acme, minutes: 1440)))
        #expect(
            outcome(.start(acme, minutes: 1441), in: state)
                == BarResult(.start(acme, minutes: 1441), refusal: .blockTooLong),
        )
        #expect(outcome(.start(acme, minutes: nil), in: state) == BarResult(.start(acme, minutes: 2000)))
    }
}

@Test func `what is typed reaches the right result in the timer's state`() throws {
    let desk = try Desk()
    let workspaces = [desk.acme, desk.globex, desk.personal]
    func results(_ text: String, _ state: TimerState) -> [BarResult] {
        BarCommand.commands(for: text, in: workspaces).map { outcome($0, in: state, due: nil) }
    }

    #expect(results("ac 2h", .working) == [BarResult(.start(desk.acme, minutes: 120))])
    #expect(results("p", .paused) == [BarResult(.resume), BarResult(.start(desk.personal, minutes: 25))])
    #expect(results("b", .paused) == [BarResult(.startBreak(minutes: 15), refusal: .paused)])
    #expect(results("break 10", .idle) == [BarResult(.startBreak(minutes: 10))])
    #expect(results("e", .idle) == [BarResult(.endBlock, refusal: .nothingRunning)])
    #expect(results("+15", .idleBreak) == [BarResult(.extend)])
    #expect(results("", .working).isEmpty)
    #expect(results("ac 24h", .idle) == [BarResult(.start(desk.acme, minutes: 1440))])
    #expect(results("ac 1441", .idle) == [BarResult(.start(desk.acme, minutes: 1441), refusal: .blockTooLong)])
    #expect(results("ac 9999999999999999h", .working).map(\.refusal) == [.blockTooLong])
}

// MARK: - Starts on an issue

/// The rows `command` gives in `state`, with no break due and 15 minutes as
/// the last break length used.
private func rows(_ command: BarCommand, in state: TimerState) -> [BarResult] {
    command.results(in: state, dueBreakMinutes: nil, lastBreakMinutes: 15)
}

@Test func `ac 2h ACM-412 starts on Web shop with that issue, and the row after it starts without it`() throws {
    let desk = try IssueDesk()
    let (acme, workspaces) = (desk.desk.acme, [desk.desk.acme, desk.desk.globex, desk.desk.personal])
    let onIssue = BarResult(.start(acme, minutes: 120, issue: .key("ACM-412", project: desk.webShop)))
    for text in ["ac 2h ACM-412", "ac 2h 412", "AC 2H acm-412"] {
        for state in TimerState.allCases {
            let results = BarCommand.commands(for: text, in: workspaces).flatMap { rows($0, in: state) }
            #expect(results == [onIssue, BarResult(.startWithoutIssue(acme, minutes: 120))], "\(text) \(state)")
        }
    }
}

@Test func `a start on a key without a length takes the default length in both rows`() throws {
    let desk = try IssueDesk()
    let acme = desk.desk.acme
    let key = BarIssue.key("ACM-412", project: desk.webShop)
    for state in TimerState.allCases {
        #expect(rows(.start(acme, minutes: nil, issue: key), in: state) == [
            BarResult(.start(acme, minutes: 60, issue: key)), BarResult(.startWithoutIssue(acme, minutes: 60)),
        ])
    }
}

@Test func `a refused key refuses its start with its reason, and the start without the issue is not refused`() throws {
    let desk = try Desk()
    let globex = desk.globex
    for refusal in [
        BarRefusal.noProject(prefix: "GLX"), .severalProjects(prefix: "GLX"), .noJiraProject, .severalJiraProjects,
        .noScope(project: "Data platform"),
    ] {
        for state in TimerState.allCases {
            #expect(rows(.start(globex, minutes: 60, issue: .refused(refusal)), in: state) == [
                BarResult(.start(globex, minutes: 60, issue: .refused(refusal)), refusal: refusal),
                BarResult(.startWithoutIssue(globex, minutes: 60)),
            ])
        }
    }
}

@Test func `a length longer than a day refuses both rows, and says so before the key's reason`() throws {
    let desk = try IssueDesk()
    let acme = desk.desk.acme
    let refused = BarIssue.refused(.noProject(prefix: "ACMAPP"))
    let key = BarIssue.key("ACM-1", project: desk.webShop)
    for issue in [refused, key] {
        #expect(rows(.start(acme, minutes: 1500, issue: issue), in: .idle) == [
            BarResult(.start(acme, minutes: 1500, issue: issue), refusal: .blockTooLong),
            BarResult(.startWithoutIssue(acme, minutes: 1500), refusal: .blockTooLong),
        ])
    }
    // A default length longer than a day is never refused, with a key or without.
    acme.defaultBlockMinutes = 2000
    #expect(rows(.start(acme, minutes: nil, issue: refused), in: .working) == [
        BarResult(.start(acme, minutes: 2000, issue: refused), refusal: refused.refusal),
        BarResult(.startWithoutIssue(acme, minutes: 2000)),
    ])
    let workspaces = [acme, desk.desk.globex, desk.desk.personal]
    let typed = BarCommand.commands(for: "ac 25h ACM-1", in: workspaces).flatMap { rows($0, in: .idle) }
    #expect(typed.map(\.refusal) == [.blockTooLong, .blockTooLong])
}

@Test func `a start without a key, and every other command, gives one row`() throws {
    let desk = try IssueDesk()
    let commands: [BarCommand] = [
        .start(desk.desk.acme, minutes: 120), .start(desk.desk.acme, minutes: nil), .pause, .resume,
        .takeBreak(minutes: nil), .takeBreak(minutes: 10), .extend, .end,
    ]
    for command in commands {
        for state in TimerState.allCases {
            #expect(rows(command, in: state) == [command.result(in: state, dueBreakMinutes: nil, lastBreakMinutes: 15)])
        }
    }
    #expect(BarCommand.commands(for: "ac 1h 30", in: [desk.desk.acme]).flatMap { rows($0, in: .idle) }
        == [BarResult(.start(desk.desk.acme, minutes: 90))])
}

@Test func `a fitting key has no reason, and a refused one has its own`() throws {
    let desk = try IssueDesk()
    #expect(BarIssue.key("ACM-412", project: desk.webShop).refusal == nil)
    #expect(BarIssue.refused(.noJiraProject).refusal == .noJiraProject)
}

// MARK: - ⌘ Return

@Test func `command Return takes the row without the issue after a start on a key, fitting or refused`() throws {
    let desk = try IssueDesk()
    let workspaces = [desk.desk.acme, desk.desk.globex, desk.desk.personal]
    func row(_ text: String, selected: Int) -> Int {
        let results = BarCommand.commands(for: text, in: workspaces).flatMap { rows($0, in: .working) }
        return BarCommand.commandReturnRow(in: results, selected: selected)
    }
    #expect(row("ac 2h 412", selected: 0) == 1)
    #expect(row("ac 2h ACMAPP-3", selected: 0) == 1)
    // On the row without the issue itself, as Return.
    #expect(row("ac 2h 412", selected: 1) == 1)
    #expect(row("ac 2h ACMAPP-3", selected: 1) == 1)
}

@Test func `command Return takes the selected row on any other row, out of range and with no rows`() throws {
    let desk = try IssueDesk()
    let workspaces = [desk.desk.acme, desk.desk.globex, desk.desk.personal]
    func row(_ text: String, selected: Int) -> Int {
        let results = BarCommand.commands(for: text, in: workspaces).flatMap { rows($0, in: .working) }
        return BarCommand.commandReturnRow(in: results, selected: selected)
    }
    #expect(row("ac 2h", selected: 0) == 0)
    // Pause, then Personal at its default length.
    #expect(row("p", selected: 0) == 0)
    #expect(row("p", selected: 1) == 1)
    for selected in [-1, 2, 5] {
        #expect(row("ac 2h 412", selected: selected) == selected)
    }
    #expect(BarCommand.commandReturnRow(in: [], selected: 0) == 0)
    // A start on a key that is the last row, or not followed by its row without the issue.
    let onKey = BarResult(.start(desk.desk.acme, minutes: 120, issue: .key("ACM-412", project: desk.webShop)))
    #expect(BarCommand.commandReturnRow(in: [onKey], selected: 0) == 0)
    #expect(BarCommand.commandReturnRow(in: [onKey, BarResult(.pause)], selected: 0) == 0)
}

@Test func `each start on a key keeps its row without the issue right after it, in reading order`() throws {
    let desk = try IssueDesk()
    let (acme, copy) = (desk.desk.acme, Workspace(name: "Acme 2", color: .teal, sortOrder: 3))
    desk.context.insert(copy)
    let results = BarCommand.commands(for: "acme 2 ACM-412", in: [acme, copy]).flatMap { rows($0, in: .idle) }
    let noACM = BarRefusal.noProject(prefix: "ACM")
    #expect(results == [
        BarResult(.start(copy, minutes: 60, issue: .refused(noACM)), refusal: noACM),
        BarResult(.startWithoutIssue(copy, minutes: 60)),
        BarResult(.start(acme, minutes: 2, issue: .key("ACM-412", project: desk.webShop))),
        BarResult(.startWithoutIssue(acme, minutes: 2)),
    ])
    #expect(BarCommand.commandReturnRow(in: results, selected: 0) == 1)
    #expect(BarCommand.commandReturnRow(in: results, selected: 2) == 3)
}
