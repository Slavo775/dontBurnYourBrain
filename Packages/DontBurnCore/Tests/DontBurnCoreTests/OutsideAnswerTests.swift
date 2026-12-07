@testable import DontBurnCore
import Foundation
import Testing

// Card #139: the app's answer to the hook tool, the address it goes back to,
// and the lines the terminal prints.

// MARK: - The answer

@Test func `an answer reads back as it was sent, taken or refused`() throws {
    let taken = OutsideAnswer(text: "Started Acme for 2 h.")
    let refused = OutsideAnswer(refusal: .switchedOff)

    #expect(OutsideAnswer(message: taken.message) == taken)
    #expect(OutsideAnswer(message: refused.message) == refused)
    #expect(!taken.isRefused)
    #expect(refused.isRefused)
    #expect(refused.text == "Commands from outside are off. Switch them on in the app's Settings, General.")
    let json = try #require(try JSONSerialization.jsonObject(with: taken.message) as? [String: Any])
    #expect(json["refused"] as? Bool == false)
    #expect(json["text"] as? String == "Started Acme for 2 h.")
}

@Test func `the app cuts a long text to 512 scalars, so even escaped it fits the answer's size`() throws {
    let long = OutsideAnswer(text: String(repeating: "a", count: 600))
    let read = try #require(OutsideAnswer(message: long.message))
    #expect(read.text == String(repeating: "a", count: 512))

    // Each control character is escaped in six bytes, the worst case.
    let escaped = OutsideAnswer(text: String(repeating: "\u{1}", count: 600)).message
    #expect(escaped.count <= OutsideAnswer.maximumSize)
    #expect(try #require(OutsideAnswer(message: escaped)).text.isEmpty)
}

@Test func `an answer larger than 4096 bytes, or not an answer, is none`() {
    func answer(ofSize size: Int) -> Data {
        let head = #"{"refused":false,"text":""#, tail = #""}"#
        return Data((head + String(repeating: "a", count: size - head.utf8.count - tail.utf8.count) + tail).utf8)
    }
    #expect(OutsideAnswer(message: answer(ofSize: OutsideAnswer.maximumSize)) != nil)
    #expect(OutsideAnswer(message: answer(ofSize: OutsideAnswer.maximumSize + 1)) == nil)
    for message in ["", "Started Acme for 2 h.", "{}", #"{"text":"Acme"}"#, #"{"refused":"no","text":"Acme"}"#] {
        #expect(OutsideAnswer(message: Data(message.utf8)) == nil, "\(message)")
    }
}

@Test func `the tool takes control and invisible characters out of an answer, so it prints as one line`() throws {
    let text = "Nothing\u{1B}[2J is\n running\u{2028}.\u{200B}\u{7}\u{200D}"
    let json = try JSONSerialization.data(withJSONObject: ["refused": true, "text": text])
    let answer = try #require(OutsideAnswer(message: json))
    #expect(answer.text == "Nothing[2J is running.\u{200D}")
    #expect(answer.isRefused)
}

// MARK: - Where the answer goes

@Test func `a sender that bound a path has an address to answer, and an unbound sender has none`() throws {
    var template = Array("/tmp/dontburn-test.XXXXXX".utf8CString)
    let folder = try #require(mkdtemp(&template).map { String(cString: $0) })
    let (appPath, toolPath) = (folder + "/app", folder + "/answer")
    let receiver = socket(AF_UNIX, SOCK_DGRAM, 0), bound = socket(AF_UNIX, SOCK_DGRAM, 0)
    let unbound = socket(AF_UNIX, SOCK_DGRAM, 0)
    defer {
        for descriptor in [receiver, bound, unbound] {
            close(descriptor)
        }
        unlink(appPath)
        unlink(toolPath)
        rmdir(folder)
    }
    let app = try UnixSocketAddress(path: appPath), tool = try UnixSocketAddress(path: toolPath)
    #expect(app.withSocketAddress { bind(receiver, $0, $1) } == 0)
    #expect(tool.withSocketAddress { bind(bound, $0, $1) } == 0)
    let message = Array(#"{"dontburn_request":"status"}"#.utf8)

    func senderOfNext(from client: Int32) -> UnixSocketAddress? {
        _ = app.withSocketAddress { sendto(client, message, message.count, MSG_DONTWAIT, $0, $1) }
        var buffer = [UInt8](repeating: 0, count: 64), sender = sockaddr_un()
        var length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let count = withUnsafeMutablePointer(to: &sender) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                recvfrom(receiver, &buffer, buffer.count, MSG_DONTWAIT, $0, &length)
            }
        }
        #expect(count == message.count)
        return UnixSocketAddress(sender: sender, length: length)
    }

    #expect(senderOfNext(from: unbound) == nil)
    let answerAddress = try #require(senderOfNext(from: bound))
    // The answer sent to that address reaches the sender that bound it.
    let answer = Array(#"{"refused":false,"text":"Nothing is running."}"#.utf8)
    let sent = answerAddress.withSocketAddress { sendto(receiver, answer, answer.count, MSG_DONTWAIT, $0, $1) }
    var buffer = [UInt8](repeating: 0, count: 128)
    let count = recv(bound, &buffer, buffer.count, MSG_DONTWAIT)
    #expect(sent == answer.count)
    #expect(Array(buffer.prefix(max(count, 0))) == answer)
}

@Test func `an address with no path, or of another family, is none`() {
    let pathStart = socklen_t(MemoryLayout<sockaddr_un>.offset(of: \.sun_path) ?? 2)
    #expect(UnixSocketAddress(sender: sockaddr_un(), length: 0) == nil)

    var unix = sockaddr_un()
    unix.sun_family = sa_family_t(AF_UNIX)
    #expect(UnixSocketAddress(sender: unix, length: pathStart) == nil)
    // A full length, but the path is empty.
    #expect(UnixSocketAddress(sender: unix, length: socklen_t(MemoryLayout<sockaddr_un>.size)) == nil)

    unix.sun_path.0 = CChar(UInt8(ascii: "/"))
    #expect(UnixSocketAddress(sender: unix, length: pathStart + 1) != nil)
    var other = unix
    other.sun_family = sa_family_t(AF_INET)
    #expect(UnixSocketAddress(sender: other, length: socklen_t(MemoryLayout<sockaddr_un>.size)) == nil)
}

// MARK: - What the terminal prints

@Test func `each action taken prints what was done, with lengths in minutes and hours`() throws {
    let desk = try IssueDesk()
    let acme = desk.desk.acme
    let unnamed = Workspace(name: "  ", color: .teal, sortOrder: 3)
    let lines: [(BarAction, String)] = [
        (.start(acme, minutes: 120), "Started Acme for 2 h."),
        (
            .start(acme, minutes: 90, issue: .key("ACM-412", project: desk.webShop)),
            "Started Acme for 1 h 30 min on ACM-412.",
        ),
        (.start(acme, minutes: 25, issue: .refused(.noJiraProject)), "Started Acme for 25 min."),
        (.startWithoutIssue(acme, minutes: 60), "Started Acme for 1 h."),
        (.start(unnamed, minutes: 45), "Started an unnamed workspace for 45 min."),
        (.pause, "Paused the block."),
        (.resume, "Resumed the block."),
        (.startBreak(minutes: 15), "Started a 15 min break."),
        (.plannedBreak(minutes: 10), "Started a 10 min break."),
        (.endBreak, "Ended the break."),
        (.extend, "Added 15 minutes."),
        (.endBlock, "Ended the block."),
    ]
    for (action, text) in lines {
        #expect(OutsideCommand.doneText(for: action) == text)
    }
}

@Test func `only the command bar's start without the typed key is off the allowed list`() throws {
    let acme = try Desk().acme
    let allowed: [BarAction] = [
        .start(acme, minutes: 60), .start(acme, minutes: 60, issue: .refused(.noJiraProject)), .pause, .resume,
        .startBreak(minutes: 15), .plannedBreak(minutes: 10), .endBreak, .extend, .endBlock,
    ]
    for action in allowed {
        #expect(OutsideCommand.isAllowed(action), "\(action)")
    }
    #expect(!OutsideCommand.isAllowed(.startWithoutIssue(acme, minutes: 60)))
}

@Test func `status prints what runs, how long is left, and its issue`() throws {
    #expect(OutsideCommand.statusText(of: nil) == "Nothing is running.")

    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    var panel = try #require(try CompactPanel(status: desk.engine.settle(at: at(36)), block: desk.block(), tracked: 0))
    #expect(OutsideCommand.statusText(of: panel) == "Acme block on ACM-412, 24 min left.")

    let engine = desk.desk.engine
    try engine.start(desk.desk.globex, minutes: 120, at: at(40))
    panel = try #require(try CompactPanel(status: engine.settle(at: at(76)), block: desk.block(), tracked: 0))
    #expect(OutsideCommand.statusText(of: panel) == "Globex block, 1:24 left.")

    try engine.pause(at: at(76))
    panel = try #require(try CompactPanel(status: engine.settle(at: at(80)), block: desk.block(), tracked: 0))
    #expect(OutsideCommand.statusText(of: panel) == "Globex block, paused, 1:24 left.")

    try engine.resume(at: at(80))
    try engine.startBreak(minutes: 15, at: at(80))
    panel = try #require(try CompactPanel(status: engine.settle(at: at(81)), block: desk.block(), tracked: 0))
    #expect(OutsideCommand.statusText(of: panel) == "Break from Globex, 14 min left.")

    let idle = try #require(IdleBreak(start: nine, end: at(15)))
    let idlePanel = CompactPanel(idleBreak: idle, at: at(1), tracked: 0)
    #expect(OutsideCommand.statusText(of: idlePanel) == "Break, 14 min left.")
}

@Test func `a workspace with a blank name reads as the block`() throws {
    let desk = try Desk()
    let unnamed = Workspace(name: " ", color: .teal, sortOrder: 3)
    desk.context.insert(unnamed)
    try desk.engine.start(unnamed, minutes: 120, at: nine)
    var panel = try #require(try CompactPanel(
        status: desk.engine.settle(at: at(36)), block: desk.engine.runningBlock(), tracked: 0,
    ))
    #expect(OutsideCommand.statusText(of: panel) == "Block, 1:24 left.")

    try desk.engine.startBreak(minutes: 15, at: at(36))
    panel = try #require(try CompactPanel(
        status: desk.engine.settle(at: at(37)), block: desk.engine.runningBlock(), tracked: 0,
    ))
    #expect(OutsideCommand.statusText(of: panel) == "Break from the block, 14 min left.")
}

@Test func `every refusal of the command bar prints its own reason`() {
    let lines: [(BarRefusal, String)] = [
        (.nothingRunning, "Nothing is running."),
        (.paused, "The block is paused. Resume first."),
        (.notPaused, "Nothing is paused."),
        (.onBreak, "A break is already running."),
        (.noBlock, "No block is running."),
        (.tooLong, "A break can't be longer than a day."),
        (.blockTooLong, "A block can't be longer than a day."),
        (.noProject(prefix: "ACMAPP"), "No tracked project of the workspace uses ACMAPP."),
        (.severalProjects(prefix: "ACM"), "More than one project of the workspace uses ACM."),
        (.noJiraProject, "No tracked project of the workspace uses Jira."),
        (.severalJiraProjects, "More than one project of the workspace uses Jira. Send the whole key."),
        (.noScope(project: "Web shop"), "Choose a Jira project for Web shop under Tracker in Settings."),
        (.noScope(project: " "), "Choose a Jira project for the project under Tracker in Settings."),
    ]
    for (refusal, text) in lines {
        #expect(OutsideRefusal.refused(refusal).text == text)
    }
    #expect(OutsideRefusal.tooLong.text == "The command is longer than 200 characters.")
    #expect(OutsideRefusal.notAllowed.text == "This command can't come from outside the app.")
}
