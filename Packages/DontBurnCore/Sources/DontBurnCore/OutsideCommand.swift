import Foundation

// The hook tool's `run` and `status` commands hand the app one command in the
// command bar's grammar, or ask what is running. A command acts only while
// "Commands from outside" is on in Settings, General, and then it counts as
// the owner's own click. Everything here decides from values passed in, so it
// is tested without the app or a socket. The text of a command is only ever
// input to the command bar's parser: never a path, never opened, never run,
// and never logged.

public extension OutsideCommand {
    /// What `text` does in the timer's `state`, with `workspaces` in their
    /// order, or why it is refused.
    ///
    /// The text is checked first, as ``check(_:)`` says. It must give exactly
    /// one command through ``BarCommand/commands(for:in:)``, or it is refused
    /// as ``OutsideRefusal/noMatch`` or ``OutsideRefusal/ambiguous(_:)``, which
    /// lists what it could mean, as `p` gives Pause and a start for Personal.
    /// That command's own row decides, as
    /// ``BarCommand/result(in:dueBreakMinutes:lastBreakMinutes:dayOff:)`` gives it
    /// with `dueBreakMinutes` and `lastBreakMinutes`: one that is not on the
    /// list of ``isAllowed(_:)`` is ``OutsideRefusal/notAllowed``, and one the
    /// timer's state refuses is ``OutsideRefusal/refused(_:)`` with its reason.
    /// A start the bar would ask about first, its workspace off in `dayOff`,
    /// is ``OutsideRefusal/outOfOffice(workspace:isAllDay:)``: only the app asks.
    static func action(
        for text: String, in state: TimerState, workspaces: [Workspace], dueBreakMinutes: Int?, lastBreakMinutes: Int,
        dayOff: DayOff? = nil,
    ) throws(OutsideRefusal) -> BarAction {
        try check(text)
        let commands = BarCommand.commands(for: text, in: workspaces)
        guard let command = commands.first else { throw .noMatch }
        guard commands.count == 1 else { throw .ambiguous(commands.map(description(of:))) }
        let result = command.result(
            in: state, dueBreakMinutes: dueBreakMinutes, lastBreakMinutes: lastBreakMinutes, dayOff: dayOff,
        )
        guard isAllowed(result.action) else { throw .notAllowed }
        if let refusal = result.refusal {
            throw .refused(refusal)
        }
        if let off = result.timeOff, case let .start(workspace, _, _) = result.action {
            throw .outOfOffice(workspace: workspace.name, isAllDay: off == .allDay)
        }
        return result.action
    }

    /// Whether a command from outside may take `action`: start a block, on a
    /// typed key or not, take, start or end a break, add 15 minutes, pause,
    /// resume and end. Not the bar's start without the typed key, which only
    /// ⌘ Return takes, a day off taken or taken back, or a planned block. A
    /// new action is off the list until it is added here, and never one that
    /// sends time to a tracker, changes a setting or removes data.
    static func isAllowed(_ action: BarAction) -> Bool {
        switch action {
        case .start, .pause, .resume, .startBreak, .plannedBreak, .endBreak, .extend, .endBlock: true
        case .startWithoutIssue, .takeDayOff, .takeBackDayOff, .startPlanned: false
        }
    }

    /// What the terminal prints once `action` was taken, such as "Started Acme for 2 h."
    static func doneText(for action: BarAction) -> String {
        switch action {
        case let .start(workspace, minutes, issue):
            "Started \(name(workspace.name)) for \(length(minutes))\(on(issue))."
        case let .startWithoutIssue(workspace, minutes):
            "Started \(name(workspace.name)) for \(length(minutes))."
        case .pause: "Paused the block."
        case .resume: "Resumed the block."
        case let .startBreak(minutes), let .plannedBreak(minutes): "Started a \(length(minutes)) break."
        case .endBreak: "Ended the break."
        case .extend: "Added \(TimerEngine.defaultExtendMinutes) minutes."
        case .endBlock: "Ended the block."
        // Never taken from outside, see isAllowed(_:).
        case .takeDayOff, .takeBackDayOff: "Changed today's time off."
        case .startPlanned: "Started the planned block."
        }
    }

    /// What the terminal prints for `status`: what `panel` shows, an own task by its reference or not
    /// at all, or that nothing is running when it is `nil`, such as "Acme block, 1:24 left."
    static func statusText(of panel: CompactPanel?) -> String {
        guard let panel else { return "Nothing is running." }
        // The panel's clock is minutes alone under an hour, otherwise hours and minutes.
        let left = panel.clock.contains(":") ? "\(panel.clock) left" : "\(panel.clock) min left"
        let issue = panel.issueWords?.key.map { " on \($0)" } ?? ""
        let block = (panel.name.isEmpty ? "Block" : "\(panel.name) block") + issue
        return switch panel.state {
        case .idle: "Nothing is running."
        case .working: "\(block), \(left)."
        case .paused: "\(block), paused, \(left)."
        case .onBreak: "Break from \(panel.name.isEmpty ? "the block" : panel.name), \(left)."
        case .idleBreak: "Break, \(left)."
        }
    }

    /// `command` as an ambiguous text's answer lists it, such as "start Personal" or "break for 15 min".
    internal static func description(of command: BarCommand) -> String {
        switch command {
        case let .start(workspace, minutes, issue):
            "start \(name(workspace.name))" + (minutes.map { " for \(length($0))" } ?? "") + on(issue)
        case .pause: "pause"
        case .resume: "resume"
        case .takeBreak(nil): "break"
        case let .takeBreak(minutes?): "break for \(length(minutes))"
        case .extend: "+\(TimerEngine.defaultExtendMinutes)"
        case .end: "end"
        }
    }

    /// " on ACM-412" for a typed key that fits a project, otherwise nothing.
    private static func on(_ issue: BarIssue?) -> String {
        guard case let .key(key, _)? = issue else { return "" }
        return " on \(key)"
    }

    /// A length such as `25 min`, `2 h` or `1 h 30 min`.
    internal static func length(_ minutes: Int) -> String {
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        return switch (hours, rest) {
        case (0, _): "\(minutes) min"
        case (_, 0): "\(hours) h"
        default: "\(hours) h \(rest) min"
        }
    }
}
