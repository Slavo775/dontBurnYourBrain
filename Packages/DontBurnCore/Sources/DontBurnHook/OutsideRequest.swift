import Foundation

// What the hook tool's `run` and `status` commands and the app say to each
// other: the request, the refusals and the answer, with the checks both sides
// make. What a command does is decided in the app, by the rest of
// ``OutsideCommand`` in DontBurnCore.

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

    /// A name as typed, or "an unnamed workspace" when it is blank.
    package static func name(_ name: String) -> String {
        name.isBlank ? "an unnamed workspace" : name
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
