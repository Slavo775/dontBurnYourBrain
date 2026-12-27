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

    /// Whether `address` shows a task in the Tasks app, rather than a page in the browser.
    public static func isTaskAddress(_ address: URL) -> Bool {
        address.scheme == scheme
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
