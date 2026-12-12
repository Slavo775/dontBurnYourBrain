@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #187: planned blocks and breaks that start by themselves, as the
// setting "Start planned blocks" says, on Monday 7 December 2026 in Prague,
// on the sample workspaces of ``Desk``, planned at 8:00 around
// ``mondayMeetings``. A meeting holds a start only where a test passes it to
// the plan. Every title is invented.

/// The two settings under which a planned item may start by itself.
let startingSettings: [AutoStart.Setting] = [.whenBlockEnds, .atTheirTime]

/// Today's plan at `now`, with `events` in the desk's two calendars and the time off of the store.
func autoPlan(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date) throws -> DuePlan {
    try DuePlan(dayOff(desk, events, at: now), in: desk.context, calendar: prague)
}

/// The rule with `setting`, nothing running and here since 8:00 unless said.
func autoRule(
    _ setting: AutoStart.Setting, timer: TimerState = .idle, lastRun: AutoStart.LastRun? = nil,
    presence: AutoStart.Presence = .present(since: morning), since: Date = .distantPast, skipped: Set<UUID> = [],
) -> AutoStart {
    AutoStart(setting: setting, since: since, timer: timer, lastRun: lastRun, presence: presence, skipped: skipped)
}

/// A run that ran out by itself at `end`.
func ranOut(_ end: Date) -> AutoStart.LastRun {
    AutoStart.LastRun(end: end, ranOut: true)
}

/// A run that was ended by hand at `end`.
func endedByHand(_ end: Date) -> AutoStart.LastRun {
    AutoStart.LastRun(end: end, ranOut: false)
}

/// `date` on Prague's clock as `11:00`, or `11:00:30` with seconds.
func clockLine(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute, .second], from: date)
    let second = parts.second.map { $0 == 0 ? "" : String(format: ":%02ld", $0) } ?? ""
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0) + second
}

/// `decision` as a line: `none`, `held 11:40`, `wait Acme 11:00+60`, or
/// `start Acme 11:00+60 at 11:00`, with ` after run-out` when it says so.
func decisionLine(_ decision: AutoStart.Decision) -> String {
    switch decision {
    case .none:
        "none"
    case let .held(until):
        "held \(clockLine(until))"
    case let .waitForReturn(item):
        "wait \(itemLine(item) ?? "-")"
    case let .start(item, moment, afterRunOut):
        "start \(itemLine(item) ?? "-") at \(clockLine(moment))\(afterRunOut ? " after run-out" : "")"
    }
}

/// What `rule` decides on the desk's plan at `now`, with `events`, as a line.
func decided(_ rule: AutoStart, _ desk: Desk, _ events: [CalendarEvent] = [], at now: Date) throws -> String {
    try decisionLine(rule.decision(in: autoPlan(desk, events, at: now)))
}

/// The status of a block working until `end`, as the timer reports it.
func working(until end: Date) -> TimerStatus {
    TimerStatus(state: .working, plannedEnd: end, blockTimeLeft: nil, breakTimeLeft: nil)
}

/// The status of a break with nothing running that has `left` seconds left.
func onIdleBreak(left: TimeInterval) -> TimerStatus {
    TimerStatus(state: .idleBreak, plannedEnd: nil, blockTimeLeft: nil, breakTimeLeft: left)
}

/// The entries of `block`, earliest first, each as `kind start–end` on Prague's clock, `…` while open.
func blockEntryLines(_ block: TimeBlock) -> [String] {
    (block.entries ?? []).sorted { $0.start < $1.start }.map { entry in
        "\(entry.kind) \(clockLine(entry.start))–\(entry.end.map(clockLine) ?? "…")"
    }
}
