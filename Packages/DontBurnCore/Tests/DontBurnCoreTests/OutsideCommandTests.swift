@testable import DontBurnCore
import Foundation
import Testing

// Card #139: a command from outside the app, as the hook tool's `run` and
// `status` send it, and what the app decides about it before it acts.

private func message(_ json: String) -> Data {
    Data(json.utf8)
}

/// A `run` request whose message is exactly `size` bytes long.
private func runMessage(ofSize size: Int) -> Data {
    let head = #"{"dontburn_request":"run","text":""#, tail = #""}"#
    return message(head + String(repeating: "a", count: size - head.utf8.count - tail.utf8.count) + tail)
}

/// What `text` does in `state` among the sample workspaces of `desk`, with a
/// planned break of 10 minutes due and 15 minutes as the last break length.
private func action(_ text: String, in state: TimerState, among desk: Desk) throws(OutsideRefusal) -> BarAction {
    try OutsideCommand.action(
        for: text, in: state, workspaces: [desk.acme, desk.globex, desk.personal],
        dueBreakMinutes: 10, lastBreakMinutes: 15,
    )
}

// MARK: - The request

@Test func `a run and a status request read back as they were sent`() throws {
    for request in [OutsideRequest.run("acme 2h"), .run(""), .run("break 15"), .status] {
        #expect(try OutsideRequest(message: request.message) == request)
    }
    #expect(try OutsideRequest(message: message(#"{"dontburn_request":"run","text":"globex 45m"}"#))
        == .run("globex 45m"))
    #expect(try OutsideRequest(message: message(#"{"dontburn_request":"status"}"#)) == .status)
}

@Test(arguments: [
    #"{"dontburn_request":"delete"}"#,
    #"{"dontburn_request":"delete","text":"acme"}"#,
    #"{"dontburn_request":"settings","text":"acme 2h"}"#,
    #"{"dontburn_request":"RUN","text":"acme 2h"}"#,
    #"{"dontburn_request":"Status"}"#,
    #"{"dontburn_request":""}"#,
])
func `a request of any other kind is not allowed`(json: String) {
    #expect(throws: OutsideRefusal.notAllowed) { try OutsideRequest(message: message(json)) }
}

@Test(arguments: [
    "",
    "acme 2h",
    "[]",
    "{}",
    "null",
    #"{"text":"acme 2h"}"#,
    #"{"dontburn_request":7}"#,
    #"{"dontburn_request":"run"}"#,
    #"{"dontburn_request":"run","text":7}"#,
    #"{"dontburn_request":"status","text":"acme 2h"}"#,
    #"{"hook_event_name":"Stop","session_id":"acme-1"}"#,
    #"{"dontburn_issue":{"key":"ACM-412"}}"#,
])
func `a message that is not a run or status request is not a command`(json: String) {
    #expect(throws: OutsideRefusal.notACommand) { try OutsideRequest(message: message(json)) }
}

@Test func `a message up to the hook channel's size is read, and a larger one is refused before it is decoded`() {
    let largest = runMessage(ofSize: HookEvent.maximumSize)
    #expect(largest.count == HookEvent.maximumSize)
    #expect(throws: Never.self) { try OutsideRequest(message: largest) }
    #expect(throws: OutsideRefusal.tooLong) {
        try OutsideRequest(message: runMessage(ofSize: HookEvent.maximumSize + 1))
    }
    // Too large is said first, even for bytes that are no JSON at all.
    #expect(throws: OutsideRefusal.tooLong) {
        try OutsideRequest(message: Data(repeating: 0xFF, count: HookEvent.maximumSize + 1))
    }
}

// MARK: - The switch

@Test func `with the switch off every request gets the same refusal, and nothing is read`() {
    let messages = [
        OutsideRequest.run("acme 2h").message, OutsideRequest.status.message,
        message(#"{"dontburn_request":"delete"}"#), message("acme 2h"),
        runMessage(ofSize: HookEvent.maximumSize + 1),
    ]
    for request in messages {
        #expect(throws: OutsideRefusal.switchedOff) { try OutsideCommand.request(in: request, isOn: false) }
    }
}

@Test func `with the switch on a request is read as it was sent`() throws {
    #expect(try OutsideCommand.request(in: OutsideRequest.run("acme 2h").message, isOn: true) == .run("acme 2h"))
    #expect(try OutsideCommand.request(in: OutsideRequest.status.message, isOn: true) == .status)
    #expect(throws: OutsideRefusal.notAllowed) {
        try OutsideCommand.request(in: message(#"{"dontburn_request":"delete"}"#), isOn: true)
    }
}

// MARK: - The text

@Test func `a text of up to 200 Unicode scalars passes, and one more is too long`() {
    #expect(throws: Never.self) { try OutsideCommand.check(String(repeating: "a", count: 200)) }
    #expect(throws: Never.self) { try OutsideCommand.check("") }
    #expect(throws: OutsideRefusal.tooLong) { try OutsideCommand.check(String(repeating: "a", count: 201)) }
    #expect(throws: OutsideRefusal.tooLong) { try OutsideCommand.check(String(repeating: "a", count: 10000)) }
    // One character of 200 scalars: each combining mark counts.
    let stacked = "e" + String(repeating: "\u{301}", count: 199)
    #expect(stacked.count == 1)
    #expect(throws: Never.self) { try OutsideCommand.check(stacked) }
    #expect(throws: OutsideRefusal.tooLong) { try OutsideCommand.check(stacked + "\u{301}") }
}

@Test(arguments: [
    "acme\n2h", "acme 2h\n", "acme\r2h", "acme\t2h", "acme\u{0}2h", "acme 2h\u{7}", "\u{1B}[31macme 2h",
    "acme\u{7F}2h", "acme\u{85}2h", "acme\u{2028}2h", "acme\u{2029}2h", "acme\u{200B} 2h", "acme\u{2060} 2h",
    "\u{FEFF}acme 2h", "ac\u{00AD}me 2h", "acme\u{202E} 2h", "acme\u{2066} 2h", "acme 2h\u{E0001}",
])
func `a line break, a control character or an invisible one refuses the text`(text: String) {
    #expect(throws: OutsideRefusal.hiddenCharacters) { try OutsideCommand.check(text) }
}

@Test(arguments: ["Acme\u{200D}Lab 2h", "acme\u{200C}web 2h", "\u{1F469}\u{200D}\u{1F4BB} 2h", "Globex 45m", "Ácme 2h"])
func `the two joiners are allowed, as in an issue's title`(text: String) {
    #expect(throws: Never.self) { try OutsideCommand.check(text) }
}

@Test func `too long is said before hidden characters`() {
    #expect(throws: OutsideRefusal.tooLong) { try OutsideCommand.check(String(repeating: "\n", count: 201)) }
}

// MARK: - What the text does

@Test func `each allowed command gives the action the command bar would take`() throws {
    let desk = try Desk()
    #expect(try action("acme 2h", in: .idle, among: desk) == .start(desk.acme, minutes: 120))
    #expect(try action("ac 2h", in: .working, among: desk) == .start(desk.acme, minutes: 120))
    #expect(try action("globex", in: .idle, among: desk) == .start(desk.globex, minutes: 45))
    #expect(try action("pause", in: .working, among: desk) == .pause)
    #expect(try action("pause", in: .onBreak, among: desk) == .pause)
    #expect(try action("resume", in: .paused, among: desk) == .resume)
    #expect(try action("break 15", in: .working, among: desk) == .startBreak(minutes: 15))
    #expect(try action("break 15", in: .idle, among: desk) == .startBreak(minutes: 15))
    #expect(try action("break", in: .working, among: desk) == .plannedBreak(minutes: 10))
    #expect(try action("break", in: .idle, among: desk) == .startBreak(minutes: 15))
    #expect(try action("break", in: .onBreak, among: desk) == .endBreak)
    #expect(try action("break", in: .idleBreak, among: desk) == .endBreak)
    #expect(try action("+15", in: .working, among: desk) == .extend)
    #expect(try action("+15", in: .idleBreak, among: desk) == .extend)
    #expect(try action("end", in: .paused, among: desk) == .endBlock)
}

@Test func `a text that gives more than one command is refused with each of them`() throws {
    let desk = try Desk()
    #expect(throws: OutsideRefusal.ambiguous(["pause", "start Personal"])) {
        try action("p", in: .working, among: desk)
    }
    #expect(OutsideRefusal.ambiguous(["pause", "start Personal"]).text
        == "This could mean more than one command: pause, start Personal. Send more of it.")

    let copy = Workspace(name: "Acme 2", color: .teal, sortOrder: 3)
    desk.context.insert(copy)
    #expect(throws: OutsideRefusal.ambiguous(["start Acme 2", "start Acme for 2 min"])) {
        try OutsideCommand.action(
            for: "acme 2", in: .idle, workspaces: [desk.acme, copy], dueBreakMinutes: nil, lastBreakMinutes: 15,
        )
    }
}

@Test(arguments: ["hello world", "", "   ", "initech 2h", "rm -rf ~", "/etc/hosts", "acme 2h tomorrow", "+30"])
func `a text that matches no command, or names no workspace there is, is refused`(text: String) throws {
    let desk = try Desk()
    for state in TimerState.allCases {
        #expect(throws: OutsideRefusal.noMatch) { try action(text, in: state, among: desk) }
    }
}

@Test func `an archived workspace is no workspace for a command`() throws {
    let desk = try Desk()
    desk.globex.isArchived = true
    #expect(throws: OutsideRefusal.noMatch) { try action("globex 2h", in: .idle, among: desk) }
}

@Test(arguments: ["acme 2h --target=dev", "acme 2h -t dev", "--target=dev acme 2h", "acme 2h --target", "acme 2h dev"])
func `a mistyped target option sent along as text matches no command, so it never acts`(text: String) throws {
    let desk = try IssueDesk()
    let workspaces = [desk.desk.acme, desk.desk.globex, desk.desk.personal]
    for state in TimerState.allCases {
        #expect(throws: OutsideRefusal.noMatch) {
            try OutsideCommand.action(
                for: text, in: state, workspaces: workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15,
            )
        }
    }
}

@Test func `the text is checked before it is parsed, so a tab or a newline never reads as a space`() throws {
    let desk = try Desk()
    #expect(throws: OutsideRefusal.hiddenCharacters) { try action("acme\t2h", in: .idle, among: desk) }
    #expect(throws: OutsideRefusal.hiddenCharacters) { try action("acme\n2h", in: .idle, among: desk) }
    #expect(throws: OutsideRefusal.tooLong) {
        try action("acme 2h" + String(repeating: " ", count: 194), in: .idle, among: desk)
    }
    #expect(try action("acme 2h" + String(repeating: " ", count: 193), in: .idle, among: desk)
        == .start(desk.acme, minutes: 120))
}

// MARK: - Refused in the timer's state

/// A text sent in a state, and why the timer's state refuses it.
private struct Refused {
    let text: String
    let state: TimerState
    let refusal: BarRefusal

    init(_ text: String, _ state: TimerState, _ refusal: BarRefusal) {
        (self.text, self.state, self.refusal) = (text, state, refusal)
    }
}

@Test func `a command the timer's state refuses comes back with the command bar's reason`() throws {
    let desk = try Desk()
    let refusals: [Refused] = [
        Refused("pause", .idle, .nothingRunning),
        Refused("resume", .idle, .nothingRunning),
        Refused("end", .idle, .nothingRunning),
        Refused("+15", .idle, .nothingRunning),
        Refused("break 10", .paused, .paused),
        Refused("break", .paused, .paused),
        Refused("resume", .working, .notPaused),
        Refused("resume", .onBreak, .notPaused),
        Refused("break 10", .onBreak, .onBreak),
        Refused("break 10", .idleBreak, .onBreak),
        Refused("pause", .idleBreak, .noBlock),
        Refused("end", .idleBreak, .noBlock),
        Refused("break 1441", .idle, .tooLong),
        Refused("globex 25h", .idle, .blockTooLong),
        Refused("acme 1441", .working, .blockTooLong),
    ]
    for refused in refusals {
        #expect(throws: OutsideRefusal.refused(refused.refusal), "\(refused.text) in \(refused.state)") {
            try action(refused.text, in: refused.state, among: desk)
        }
    }
}

// MARK: - A start on an issue key

/// What `text` does with nothing running among `desk`'s workspaces.
private func action(_ text: String, among desk: IssueDesk) throws(OutsideRefusal) -> BarAction {
    try OutsideCommand.action(
        for: text, in: .idle, workspaces: [desk.desk.acme, desk.desk.globex, desk.desk.personal],
        dueBreakMinutes: nil, lastBreakMinutes: 15,
    )
}

@Test func `a start on a key that fits starts on that issue, never without it`() throws {
    let desk = try IssueDesk()
    let onIssue = BarAction.start(desk.desk.acme, minutes: 120, issue: .key("ACM-412", project: desk.webShop))
    for text in ["acme 2h ACM-412", "ac 2h acm-412", "acme 2h 412"] {
        #expect(try action(text, among: desk) == onIssue, "\(text)")
    }
    #expect(OutsideCommand.doneText(for: onIssue) == "Started Acme for 2 h on ACM-412.")
}

@Test func `a key that fits no project refuses the start with its reason, and does not start without it`() throws {
    let desk = try IssueDesk()
    #expect(throws: OutsideRefusal.refused(.noProject(prefix: "ACMAPP"))) {
        try action("acme 2h ACMAPP-3", among: desk)
    }
    #expect(throws: OutsideRefusal.refused(.noJiraProject)) { try action("globex 45 88", among: desk) }
    #expect(throws: OutsideRefusal.refused(.noProject(prefix: "GLX"))) { try action("globex 2h GLX-88", among: desk) }
    // A length longer than a day says so before the key's reason.
    #expect(throws: OutsideRefusal.refused(.blockTooLong)) { try action("acme 25h ACMAPP-3", among: desk) }

    desk.webShop.trackerScope = nil
    #expect(throws: OutsideRefusal.refused(.noScope(project: "Web shop"))) { try action("acme 45 412", among: desk) }

    desk.webShop.trackerScope = "ACM"
    desk.mobileApp.trackerAccount = desk.jira
    desk.mobileApp.trackerScope = "ACM"
    #expect(throws: OutsideRefusal.refused(.severalProjects(prefix: "ACM"))) {
        try action("acme 2h ACM-1", among: desk)
    }
    #expect(throws: OutsideRefusal.refused(.severalJiraProjects)) { try action("acme 45 412", among: desk) }
}
