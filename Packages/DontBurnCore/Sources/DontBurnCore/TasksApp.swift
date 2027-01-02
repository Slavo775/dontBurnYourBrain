import Foundation

// The Tasks app keeps the owner's tasks, and is an app of its own on the same
// Mac. Other apps reach it through a program inside it, which reads a call as
// one line of JSON and answers with another. Nothing of that leaves the Mac,
// so it asks for no sign-in.

/// How the Tasks app is found, and how its tasks and its folder are named.
public enum TasksApp {
    /// The app's bundle identifier, by which the system says where it is.
    public static let bundleIdentifier = "io.github.slavo775.tasks"
    /// Where inside the app its program for other apps is.
    public static let programPath = "Contents/Resources/app/bin/tasks"
    /// The longest answer of that program that is read, in bytes.
    public static let answerLimit = 4 << 20
    /// The longest text that is searched for, in characters. No title is longer.
    static let searchLimit = 1000
    /// The scheme of the addresses that name one of its tasks, or its folder in an account.
    static let scheme = "tasks-app"

    /// The longest note of an entry of time, in UTF-16 code units.
    static let noteLimit = 2000

    /// `text` as a task's number, such as `T-42`, typed in any case, or `nil`
    /// for anything else. Each task has one number, the same in every project.
    public static func key(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Nine digits always fit, and a longer number names no task.
        return text.wholeMatch(of: /[Tt]-[1-9][0-9]{0,8}/) == nil ? nil : text.uppercased()
    }

    /// The address that opens the task `key` in the Tasks app, such as
    /// `tasks-app://T-42`, or `nil` when `key` is no task's number.
    public static func address(ofTask key: String) -> URL? {
        self.key(in: key).flatMap { URL(string: "\(scheme)://\($0)") }
    }

    /// The address that shows the owner's timesheet in the Tasks app, from
    /// which he sends his time to Jira or Trello. See ``timesheetVersion``.
    public static let timesheetAddress = URL(string: "\(scheme)://timesheet")
    /// The first version that knows ``timesheetAddress``.
    public static let timesheetVersion = "0.7.0"

    /// Whether `address` shows a task in the Tasks app, rather than a page in the browser.
    public static func isTaskAddress(_ address: URL) -> Bool {
        address.scheme == scheme
    }

    /// Whether the app takes `reference` as a task's link: an `https` address,
    /// or a ticket's key such as `ACM-412`. Not a number such as `#31`, which
    /// names a card only on its board, nor the number of another task there.
    static func isLink(_ reference: String) -> Bool {
        if let address = IssueReport.address(from: reference) {
            return IssueReport.isBrowserAddress(address) && !reference.contains(/["'<>\\\s]/)
        }
        return reference.wholeMatch(of: /[A-Za-z][A-Za-z0-9_]*-[0-9]+/) != nil && key(in: reference) == nil
    }

    /// `text` as the app keeps the note of an entry of time: on one line,
    /// every line break and run of spaces as one space, without control
    /// characters and direction marks, cut to ``noteLimit``. So what the
    /// owner confirms is what is kept there.
    static func note(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        var isAfterSpace = false
        for scalar in text.unicodeScalars where !isDropped(scalar) {
            if scalar.properties.isWhitespace {
                isAfterSpace = !kept.isEmpty
                continue
            }
            if isAfterSpace {
                kept.append(" ")
                isAfterSpace = false
            }
            kept.append(scalar)
        }
        return TimeReview.capped(String(kept), to: noteLimit).trimmingCharacters(in: .whitespaces)
    }

    /// `text` as the app keeps one of several lines, such as a comment: no
    /// blanks at a line's end or around the whole, and no control characters
    /// or direction marks. So what went there is found there again, word for word.
    static func text(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !isDropped($0) }))
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .joined(separator: "\n")
            .replacing(/[ \t]+\n/, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the app takes `scalar` out of a text: a control character
    /// other than a tab and a line's end, or a mark that turns the direction
    /// of the text around it.
    private static func isDropped(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D: false
        case ..<0x20, 0x7F ... 0x9F, 0x202A ... 0x202E, 0x2066 ... 0x2069, 0xFEFF: true
        default: false
        }
    }

    /// What an account keeps as its address for the tasks in `folder`, as the
    /// app names it, or `nil` when it is no such name. No site address ever
    /// has this form, so a build that knows no Tasks app takes it for none.
    static func address(ofFolder folder: String) -> String? {
        TrelloTracker.isPlainID(folder, length: 1 ... 64) ? "\(scheme)://\(folder)" : nil
    }

    /// The folder that `address`, an account's, names, or `nil` for another kind of address.
    static func folder(inAddress address: String) -> String? {
        guard address.hasPrefix("\(scheme)://") else { return nil }
        let folder = String(address.dropFirst(scheme.count + 3))
        return self.address(ofFolder: folder) == nil ? nil : folder
    }
}

/// Why the Tasks app could not be used at all. Nothing was read or written.
public enum TasksAppError: Error, Equatable, Sendable {
    /// It is not on this Mac.
    case notInstalled
    /// A version before 0.4.0, which takes no calls of other apps.
    case tooOld
    /// It needs Node.js, which this Mac does not have, or not a new enough one.
    case needsNode
    /// The owner switched this app off there, in its Settings.
    case disconnected
    /// These are not the tasks this app was connected to, as on another Mac,
    /// where `T-42` is another task.
    case otherTasks
    /// A file of its own can't be read.
    case broken
}

/// Carries one call to the Tasks app's program and its answer back, one call
/// at a time. It does not look into either.
public protocol TasksAppCalling: Sendable {
    /// Sends `call`, one line without its line break, and returns the line that answers it.
    ///
    /// Throws a ``TasksAppError`` when the program can't work here,
    /// ``IssueTrackerError/unreachable`` when the call did not go out, and
    /// ``IssueTrackerError/noAnswer`` when it did and no answer came.
    func answer(to call: Data) async throws -> Data
}
