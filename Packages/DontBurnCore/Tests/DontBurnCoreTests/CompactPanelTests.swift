@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

private func working(left: TimeInterval) -> TimerStatus {
    TimerStatus(state: .working, plannedEnd: nil, blockTimeLeft: left, breakTimeLeft: nil)
}

// MARK: - The countdown

@Test(arguments: [
    (3600.0, "1:00", ":00"),
    (3599.0, "59", ":59"),
    (3600.9, "1:00", ":00"),
    (3661.0, "1:01", ":01"),
    (59.0, "0", ":59"),
    (0.0, "0", ":00"),
    (-5.0, "0", ":00"),
    (36000.0, "10:00", ":00"),
])
func `the countdown shows hours and minutes from one hour on, minutes alone below it, seconds apart`(
    seconds: TimeInterval, large: String, small: String,
) {
    let (clock, rest) = CompactPanel.split(seconds)
    #expect(clock == large)
    #expect(rest == small)
}

@Test func `a damaged countdown shows zero or its cap and never stops the app`() {
    for value in [TimeInterval.nan, -.infinity, -1e300] {
        let (clock, seconds) = CompactPanel.split(value)
        #expect(clock == "0")
        #expect(seconds == ":00")
    }
    for value in [TimeInterval.infinity, 1e20, TimeInterval(Int.max) * 2] {
        let (clock, seconds) = CompactPanel.split(value)
        #expect(clock == "596523:14")
        #expect(seconds == ":07")
    }
}

// MARK: - What the panel shows

@Test func `nothing is shown while nothing runs`() throws {
    let desk = try Desk()
    let block = TimeBlock(workspace: desk.acme, plannedStart: nine, plannedMinutes: 60, state: .running)
    #expect(CompactPanel(status: .idle, block: block, tracked: 0) == nil)
    #expect(CompactPanel(status: working(left: 60), block: nil, tracked: 0) == nil)
}

@Test func `while working the panel shows the block's countdown and its planned length`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, at: nine)
    let status = try desk.engine.settle(at: at(36))

    let panel = try #require(CompactPanel(status: status, block: desk.engine.runningBlock(), tracked: 600))

    #expect(panel.name == "Acme")
    #expect(panel.color == .teal)
    #expect(panel.state == .working)
    #expect(panel.clock == "1:24")
    #expect(panel.seconds == ":00")
    #expect(panel.line == .leftOf("2:00"))
    #expect(abs(panel.progress - 0.3) < 1e-9)
    #expect(panel.trackedToday == "0:10")
}

@Test func `while paused the line says paused and the countdown stands still`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 120, at: nine)
    try desk.engine.pause(at: at(36))

    let early = try #require(try CompactPanel(
        status: desk.engine.settle(at: at(40)), block: desk.engine.runningBlock(), tracked: 0,
    ))
    let late = try #require(try CompactPanel(
        status: desk.engine.settle(at: at(50)), block: desk.engine.runningBlock(), tracked: 0,
    ))

    #expect(early.line == .paused)
    #expect(early.clock == "1:24")
    #expect(late.clock == early.clock)
    #expect(late.seconds == early.seconds)
    #expect(late.progress == early.progress)
}

@Test func `on a break the countdown counts the break and the line names the workspace to return to`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.globex, minutes: 120, at: nine)
    try desk.engine.startBreak(minutes: 5, at: at(30))

    let panel = try #require(try CompactPanel(
        status: desk.engine.settle(at: at(31.5)), block: desk.engine.runningBlock(), tracked: 0,
    ))

    #expect(panel.state == .onBreak)
    #expect(panel.clock == "3")
    #expect(panel.seconds == ":30")
    #expect(panel.line == .onBreak(returnTo: "Globex"))
}

/// The panel on a five-minute break, a minute in, in Globex renamed to `name`.
private func onBreak(inGlobexNamed name: String) throws -> CompactPanel {
    let desk = try Desk()
    desk.globex.name = name
    try desk.engine.start(desk.globex, minutes: 120, at: nine)
    try desk.engine.startBreak(minutes: 5, at: at(30))
    return try #require(try CompactPanel(
        status: desk.engine.settle(at: at(31)), block: desk.engine.runningBlock(), tracked: 0,
    ))
}

@Test(arguments: ["", "   ", "\t", "\n"])
func `a workspace with a blank name gives the panel no name, in the header and the break line`(name: String) throws {
    let panel = try onBreak(inGlobexNamed: name)

    #expect(panel.name == "")
    #expect(panel.line == .onBreak(returnTo: ""))
}

@Test func `a workspace name with spaces around it is shown as typed`() throws {
    let panel = try onBreak(inGlobexNamed: " Globex ")

    #expect(panel.name == " Globex ")
    #expect(panel.line == .onBreak(returnTo: " Globex "))
}

@Test func `on a break without a planned length the countdown counts the block`() throws {
    let desk = try Desk()
    let block = TimeBlock(workspace: desk.acme, plannedStart: nine, plannedMinutes: 60, state: .running)
    let status = TimerStatus(state: .onBreak, plannedEnd: nil, blockTimeLeft: 1800, breakTimeLeft: nil)

    let panel = try #require(CompactPanel(status: status, block: block, tracked: 0))

    #expect(panel.clock == "30")
}

@Test func `on a break with nothing running the panel shows the break's countdown and line, and no workspace`() throws {
    let resting = try #require(IdleBreak(start: nine, end: at(15)))

    let panel = CompactPanel(idleBreak: resting, at: at(2.5), tracked: 600)

    #expect(panel.name.isEmpty)
    #expect(panel.state == .idleBreak)
    #expect(panel.clock == "12")
    #expect(panel.seconds == ":30")
    #expect(panel.line == .idleBreak)
    #expect(abs(panel.progress - 2.5 / 15) < 1e-9)
    #expect(panel.trackedToday == "0:10")
}

@Test func `a sixty minute break with nothing running shows 1:00, and 0 with a full strip at its end`() throws {
    let resting = try #require(IdleBreak(start: nine, end: at(60)))

    let start = CompactPanel(idleBreak: resting, at: nine, tracked: 0)
    let end = CompactPanel(idleBreak: resting, at: at(61), tracked: 0)

    #expect(start.clock == "1:00")
    #expect(start.seconds == ":00")
    #expect(start.progress == 0)
    #expect(end.clock == "0")
    #expect(end.seconds == ":00")
    #expect(end.progress == 1)
}

@Test func `a block without a workspace shows no name and the first color`() throws {
    let block = TimeBlock(workspace: nil, plannedStart: nine, plannedMinutes: 60, state: .running)
    let panel = try #require(CompactPanel(status: working(left: 60), block: block, tracked: 0))
    #expect(panel.name.isEmpty)
    #expect(panel.color == .teal)
}

@Test(arguments: [
    (60, 3600.0, 0.0),
    (60, 1800.0, 0.5),
    (60, 0.0, 1.0),
    (60, 9000.0, 0.0),
    (0, 600.0, 1.0),
    (-5, 600.0, 1.0),
])
func `progress stays between zero and one`(planned: Int, left: TimeInterval, expected: Double) throws {
    let block = TimeBlock(workspace: nil, plannedStart: nine, plannedMinutes: planned, state: .running)
    let panel = try #require(CompactPanel(status: working(left: left), block: block, tracked: 0))
    #expect(panel.progress == expected)
}

// MARK: - The next redraw

@Test func `nothing is redrawn while nothing runs or the block is paused`() {
    #expect(CompactPanel.nextRedraw(status: .idle, after: nine) == nil)
    let paused = TimerStatus(state: .paused, plannedEnd: nil, blockTimeLeft: 600, breakTimeLeft: nil)
    #expect(CompactPanel.nextRedraw(status: paused, after: nine) == nil)
}

@Test func `while working the panel redraws when the next second of the block passes`() throws {
    let next = try #require(CompactPanel.nextRedraw(status: working(left: 100.25), after: nine))
    let delay = next.timeIntervalSince(nine)
    #expect(delay > 0.25)
    #expect(delay < 0.3)
}

@Test func `on a break the panel redraws with the break's seconds, or the block's without a planned break`() throws {
    let onBreak = TimerStatus(state: .onBreak, plannedEnd: nil, blockTimeLeft: 100.75, breakTimeLeft: 50.5)
    let withBreak = try #require(CompactPanel.nextRedraw(status: onBreak, after: nine))
    #expect(withBreak.timeIntervalSince(nine) > 0.5)
    #expect(withBreak.timeIntervalSince(nine) < 0.55)

    let open = TimerStatus(state: .onBreak, plannedEnd: nil, blockTimeLeft: 100.75, breakTimeLeft: nil)
    let withoutBreak = try #require(CompactPanel.nextRedraw(status: open, after: nine))
    #expect(withoutBreak.timeIntervalSince(nine) > 0.75)
    #expect(withoutBreak.timeIntervalSince(nine) < 0.8)
}

@Test func `on a break with nothing running the panel redraws with the break's seconds`() throws {
    let resting = try #require(IdleBreak(start: nine, end: nine.addingTimeInterval(50.5)))
    let next = try #require(CompactPanel.nextRedraw(status: resting.status(at: nine), after: nine))
    #expect(next.timeIntervalSince(nine) > 0.5)
    #expect(next.timeIntervalSince(nine) < 0.55)
}

@Test func `at zero the panel still redraws soon after`() throws {
    let next = try #require(CompactPanel.nextRedraw(status: working(left: 0), after: nine))
    #expect(next > nine)
    #expect(next.timeIntervalSince(nine) < 0.1)
}
