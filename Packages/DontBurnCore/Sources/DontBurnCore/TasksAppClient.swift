import Foundation
import Synchronization

/// The calls of the Tasks app's program, as this app makes them.
///
/// Every answer comes from outside the app, so its size and its shape are
/// checked, and an item of the wrong shape drops only itself. Of an error
/// only its code counts here: the app has words of its own for each.
struct TasksAppClient: Sendable {
    /// A call of the program, by the name it has there.
    enum Operation: String, Encodable {
        case hello, stamp, projects, list, get, search
        case create, update, comment, addProject, logTime, editTime

        /// Whether the call changes something there, so one without an
        /// answer may have been done.
        var isWrite: Bool {
            switch self {
            case .hello, .stamp, .projects, .list, .get, .search: false
            case .create, .update, .comment, .addProject, .logTime, .editTime: true
            }
        }
    }

    /// What `hello` answers: which program this is, and whose tasks it works with.
    struct Hello: Decodable {
        /// The version of the calls it answers. This app knows ``TasksAppClient/api``.
        let api: Int
        /// The name it gives the folder it works with, by which another folder is told apart.
        let folder: String
        /// Whether the owner lets this app in.
        let allowed: Bool
    }

    /// The version of the calls this app knows.
    static let api = 1
    /// The number of the last call, so an answer is known by its own.
    private static let lastCall = Atomic(0)

    /// What carries the calls.
    let program: any TasksAppCalling

    /// Asks the program who it is. Throws ``TasksAppError/disconnected`` when
    /// the owner switched this app off there.
    func hello() async throws -> Hello {
        let hello: Hello = try await call(.hello)
        guard hello.api == Self.api else { throw IssueTrackerError.unexpectedResponse }
        guard hello.allowed else { throw TasksAppError.disconnected }
        return hello
    }

    /// The result of `operation`, called with `arguments`, decoded, or the
    /// error its code means. A call that only reads and gets no answer throws
    /// ``IssueTrackerError/unreachable``, because nothing changed there.
    func call<Result: Decodable>(
        _ operation: Operation, _ arguments: some Encodable = NoArguments(),
    ) async throws -> Result {
        let id = Self.lastCall.wrappingAdd(1, ordering: .relaxed).newValue
        // JSON writes a line break in a text as `\n`, so a call is always one line.
        let call = try JSONEncoder().encode(Call(id: id, operation: operation, arguments: arguments))
        let line: Data
        do {
            line = try await program.answer(to: call)
        } catch IssueTrackerError.noAnswer where !operation.isWrite {
            throw IssueTrackerError.unreachable
        }
        // Why it does not decode says nothing the caller could act on.
        guard line.count <= TasksApp.answerLimit,
              let answer = try? JSONDecoder().decode(Answer<Result>.self, from: line), answer.id == id
        else { throw IssueTrackerError.unexpectedResponse }
        guard let result = answer.result else { throw Self.error(for: answer.code) }
        return result
    }

    /// The arguments of a call that takes none.
    struct NoArguments: Encodable {}

    /// The error `code` means. A code this app does not know means that the
    /// two do not fit together.
    private static func error(for code: String?) -> any Error {
        switch code {
        case "missing": IssueTrackerError.notFound
        case "busy": IssueTrackerError.busy
        case "disconnected": TasksAppError.disconnected
        case "broken": TasksAppError.broken
        case "invalid", "length", "day", "clock", "future": IssueTrackerError.refused
        default: IssueTrackerError.unexpectedResponse
        }
    }
}

/// One call, as the program reads it.
private struct Call<Arguments: Encodable>: Encodable {
    let id: Int
    let operation: TasksAppClient.Operation
    let arguments: Arguments

    enum CodingKeys: String, CodingKey {
        case id
        case operation = "op"
        case arguments = "args"
    }
}

/// An answer's envelope: the call it answers, and its result, or else the
/// code of its error. A result of the wrong shape does not decode at all.
private struct Answer<Result: Decodable>: Decodable {
    let id: Int
    let result: Result?
    let code: String?
}
