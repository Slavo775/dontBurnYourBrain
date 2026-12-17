import Foundation

// The hook tool's `run` and `status` commands hand the app one command in the
// command bar's grammar, or ask what is running. A command acts only while
// "Commands from outside" is on in Settings, General, and then it counts as
// the owner's own click. Everything here decides from values passed in, so it
// is tested without the app or a socket. The text of a command is only ever
// input to the command bar's parser: never a path, never opened, never run,
// and never logged.

/// Why the app refused a request from outside. ``text`` is the line the terminal prints.
public enum OutsideRefusal: Error, Equatable, Sendable {
    /// "Commands from outside" is off. Said for every request, so nothing else is told.
    case switchedOff
    /// The message is not a request of the hook tool's.
    case notACommand
    /// The request, or what its command would do, is not on the list a
    /// command from outside may do, see ``OutsideCommand/isAllowed(_:)``.
    case notAllowed
    /// The text is longer than ``OutsideCommand/maximumTextLength``, or the
    /// message larger than ``HookEvent/maximumSize``.
    case tooLong
    /// The text holds a line break, a control character or one that cannot be seen.
    case hiddenCharacters
    /// No command matches the text.
    case noMatch
    /// The text gives more than one command, each described as the terminal reads it.
    case ambiguous([String])
    /// The command cannot be taken in the timer's state now, for this reason.
    case refused(BarRefusal)
    /// The start's workspace, named `workspace`, is off, all day when
    /// `isAllDay`, and only a start in the app can confirm working anyway.
    case outOfOffice(workspace: String, isAllDay: Bool)
    /// The timer refused the step, or there is no store to take it on.
    case failed

    /// The line the terminal prints, in English, as the hook tool's own lines are.
    public var text: String {
        switch self {
        case .switchedOff: "Commands from outside are off. Switch them on in the app's Settings, General."
        case .notACommand: "This is not a command."
        case .notAllowed: "This command can't come from outside the app."
        case .tooLong: "The command is longer than \(OutsideCommand.maximumTextLength) characters."
        case .hiddenCharacters: "The command must be one line, with no control or invisible characters."
        case .noMatch:
            "No command matches. Send a workspace and a length, such as acme 2h,"
                + " or break 15, break, +15, pause, resume or end."
        case let .ambiguous(commands):
            "This could mean more than one command: \(commands.joined(separator: ", ")). Send more of it."
        case let .refused(reason): reason.text
        case let .outOfOffice(workspace, isAllDay):
            "\(OutsideCommand.name(workspace)) is out of office \(isAllDay ? "all day" : "now")."
                + " Start it in the app to work anyway."
        case .failed: "The timer could not do this right now."
        }
    }
}

extension BarRefusal {
    /// The command bar's reason, in English, for the terminal.
    var text: String {
        switch self {
        case .nothingRunning: "Nothing is running."
        case .paused: "The block is paused. Resume first."
        case .notPaused: "Nothing is paused."
        case .onBreak: "A break is already running."
        case .noBlock: "No block is running."
        case .tooLong: "A break can't be longer than a day."
        case .blockTooLong: "A block can't be longer than a day."
        case let .noProject(prefix): "No tracked project of the workspace uses \(prefix)."
        case let .severalProjects(prefix): "More than one project of the workspace uses \(prefix)."
        case .noJiraProject: "No tracked project of the workspace uses Jira."
        case .severalJiraProjects: "More than one project of the workspace uses Jira. Send the whole key."
        case let .noScope(project):
            "Choose a Jira project for \(project.isBlank ? "the project" : project) under Tracker in Settings."
        case .offInCalendar: "The day off comes from an Out of office entry. Change it in the calendar."
        case .offForEveryWorkspace: "Every workspace has today off. Type off alone to take it back."
        }
    }
}

/// A request the hook tool's `run` or `status` command sends to the app.
public enum OutsideRequest: Equatable, Sendable {
    /// Take one command, in the command bar's grammar, such as `acme 2h`.
    case run(String)
    /// Tell what is running.
    case status

    /// The request as the hook tool sends it: a JSON object that ``init(message:)`` reads.
    public var message: Data {
        let message = switch self {
        case let .run(text): RequestMessage(request: "run", text: text)
        case .status: RequestMessage(request: "status")
        }
        // Encoding two strings cannot fail, and an empty message is refused as no command.
        return (try? JSONEncoder().encode(message)) ?? Data()
    }

    /// The request in `message`, checked before it is trusted.
    ///
    /// Throws ``OutsideRefusal/tooLong`` before decoding anything when
    /// `message` is larger than ``HookEvent/maximumSize``,
    /// ``OutsideRefusal/notACommand`` when it is not a JSON object of a
    /// request's shape, and ``OutsideRefusal/notAllowed`` for a request that
    /// is neither `run` nor `status`. The text of `run` is checked by
    /// ``OutsideCommand/action(for:in:workspaces:dueBreakMinutes:lastBreakMinutes:dayOff:)``.
    public init(message: Data) throws(OutsideRefusal) {
        guard message.count <= HookEvent.maximumSize else { throw .tooLong }
        let decoded: RequestMessage
        do {
            decoded = try JSONDecoder().decode(RequestMessage.self, from: message)
        } catch {
            throw .notACommand
        }
        switch (decoded.request, decoded.text) {
        case let ("run", text?): self = .run(text)
        case ("status", nil): self = .status
        case ("run", nil), ("status", _): throw .notACommand
        default: throw .notAllowed
        }
    }
}

/// A request as JSON: `{"dontburn_request":"run","text":"acme 2h"}` or `{"dontburn_request":"status"}`.
private struct RequestMessage: Codable {
    let request: String
    var text: String?

    enum CodingKeys: String, CodingKey {
        case request = "dontburn_request"
        case text
    }
}

/// Why the hook tool's `run` or `status` command was refused before it reached the app.
public enum OutsideCommandLineError: Error, Equatable, Sendable {
    /// The arguments are not one of the two commands' forms.
    case usage
    /// `--target`, or `DONTBURN_TARGET` without it, names neither `dev` nor `release`.
    case target
    /// The command's text was refused, as ``OutsideCommand/check(_:)`` says.
    case text(OutsideRefusal)
}

/// The hook tool's `run` and `status` commands, with which the owner's
/// assistant starts a block or a break, or asks what is running.
///
/// Their forms are `run <command> [--target dev|release]` and `status
/// [--target dev|release]`, the option at most once, anywhere after the
/// command's name. The words of `run` that are not the option are joined by
/// single spaces, so `run acme 2h` reads as `run "acme 2h"`. Any other word
/// that starts with `-`, such as `--target=dev` or `-t`, is refused, as
/// ``HookTarget`` refuses it, so a mistyped target never sends the request
/// to the other build. No command starts with `-`, and `+15` is a word. The
/// target is chosen as for events: `--target`, otherwise `DONTBURN_TARGET`,
/// otherwise ``HookTarget/release``.
public struct OutsideCommandLine: Sendable {
    /// The build the request goes to.
    public let target: HookTarget
    /// The request for the app.
    public let request: OutsideRequest

    /// The command in `arguments`, the tool's arguments from `run` or
    /// `status` on, run with `environment`.
    ///
    /// Throws the first ``OutsideCommandLineError`` it finds, in the order
    /// usage, target, text. The text is checked here as the app checks it,
    /// so a text too long or with hidden characters never leaves the tool.
    public init(arguments: [String], environment: [String: String]) throws(OutsideCommandLineError) {
        var words: [String] = []
        var targetName: String?
        var rest = arguments.dropFirst()
        while let argument = rest.popFirst() {
            guard argument == "--target" else {
                guard !argument.hasPrefix("-") else { throw .usage }
                words.append(argument)
                continue
            }
            guard targetName == nil, let name = rest.popFirst() else { throw .usage }
            targetName = name
        }
        switch arguments.first {
        case "run" where !words.isEmpty: request = .run(words.joined(separator: " "))
        case "status" where words.isEmpty: request = .status
        default: throw .usage
        }
        guard let target = HookTarget(arguments: targetName.map { ["--target", $0] } ?? [], environment: environment)
        else { throw .target }
        self.target = target
        if case let .run(text) = request {
            do {
                try OutsideCommand.check(text)
            } catch {
                throw .text(error)
            }
        }
    }
}

/// The rules for a request from outside, and the lines the terminal prints.
public enum OutsideCommand {
    /// The longest command text, in Unicode scalars, so marks that combine
    /// into one character each count.
    public static let maximumTextLength = 200

    /// The request in `message`, or why it is refused: ``OutsideRefusal/switchedOff``
    /// for every message while `isOn` is false, otherwise as
    /// ``OutsideRequest/init(message:)`` says.
    public static func request(in message: Data, isOn: Bool) throws(OutsideRefusal) -> OutsideRequest {
        guard isOn else { throw .switchedOff }
        return try OutsideRequest(message: message)
    }

    /// Throws why `text` cannot be a command from outside: longer than
    /// ``maximumTextLength``, or holding a line break, a control character or
    /// one that cannot be seen, as an issue's title may not.
    public static func check(_ text: String) throws(OutsideRefusal) {
        guard text.unicodeScalars.count <= maximumTextLength else { throw .tooLong }
        guard !text.unicodeScalars.contains(where: IssueReport.isControl) else { throw .hiddenCharacters }
    }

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
    public static func action(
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
    public static func isAllowed(_ action: BarAction) -> Bool {
        switch action {
        case .start, .pause, .resume, .startBreak, .plannedBreak, .endBreak, .extend, .endBlock: true
        case .startWithoutIssue, .takeDayOff, .takeBackDayOff, .startPlanned: false
        }
    }

    /// What the terminal prints once `action` was taken, such as "Started Acme for 2 h."
    public static func doneText(for action: BarAction) -> String {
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
    public static func statusText(of panel: CompactPanel?) -> String {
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
    static func description(of command: BarCommand) -> String {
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

    /// A name as typed, or "an unnamed workspace" when it is blank.
    static func name(_ name: String) -> String {
        name.isBlank ? "an unnamed workspace" : name
    }

    /// A length such as `25 min`, `2 h` or `1 h 30 min`.
    static func length(_ minutes: Int) -> String {
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        return switch (hours, rest) {
        case (0, _): "\(minutes) min"
        case (_, 0): "\(hours) h"
        default: "\(hours) h \(rest) min"
        }
    }
}

/// The app's answer to a request from outside, which the hook tool prints.
public struct OutsideAnswer: Codable, Equatable, Sendable {
    /// The largest answer, in bytes. The app's socket sends up to this much,
    /// and the hook tool reads no more.
    public static let maximumSize = 4096
    /// The longest text the app sends, in Unicode scalars. Even with every
    /// scalar escaped in six bytes, the answer fits ``maximumSize``.
    static let maximumTextLength = 512

    /// Whether the request was refused, so the tool exits 1.
    public let isRefused: Bool
    /// One line for the terminal.
    public let text: String

    enum CodingKeys: String, CodingKey {
        case isRefused = "refused"
        case text
    }

    /// The answer that a request was taken, and what was done, in `text`.
    public init(text: String) {
        self.init(isRefused: false, text: text)
    }

    /// The answer that a request was refused, for `refusal`.
    public init(refusal: OutsideRefusal) {
        self.init(isRefused: true, text: refusal.text)
    }

    private init(isRefused: Bool, text: String) {
        self.isRefused = isRefused
        self.text = text
    }

    /// The answer in `message`, as the app sent it, or `nil` when it is
    /// larger than ``maximumSize`` or not an answer. Control and invisible
    /// characters are taken out of the text, so it prints as one line and
    /// never moves the terminal's cursor.
    public init?(message: Data) {
        guard message.count <= Self.maximumSize,
              // An answer that cannot be read is no answer, which is all the tool needs to know.
              let answer = try? JSONDecoder().decode(Self.self, from: message)
        else { return nil }
        self.init(
            isRefused: answer.isRefused,
            text: String(String.UnicodeScalarView(answer.text.unicodeScalars.filter { !IssueReport.isControl($0) })),
        )
    }

    /// The answer as the app sends it, its text cut to ``maximumTextLength``.
    public var message: Data {
        let answer = Self(
            isRefused: isRefused,
            text: String(String.UnicodeScalarView(text.unicodeScalars.prefix(Self.maximumTextLength))),
        )
        // Encoding a flag and a string cannot fail, and the tool reads an empty answer as none.
        return (try? JSONEncoder().encode(answer)) ?? Data()
    }
}
