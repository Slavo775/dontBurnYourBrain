@testable import DontBurnCore
import Foundation
import Synchronization

/// The folder of the stand-in's tasks, as `hello` names it.
let acmeFolder = "3d7a90c2e15b4f68"
/// The address of an account of these tasks.
let acmeTasksAddress = "tasks-app://3d7a90c2e15b4f68"

/// A program that answers each call with the text `answer` gives for it, for
/// answers the real one never gives. It keeps the calls.
final class ScriptedTasksApp: TasksAppCalling {
    private let answer: @Sendable (_ operation: String, _ id: Int) throws -> String
    private let log = Mutex<[String]>([])

    /// Answers with `answer`'s text, given the call's name and number.
    init(_ answer: @escaping @Sendable (_ operation: String, _ id: Int) throws -> String) {
        self.answer = answer
    }

    /// Answers `hello` as the real one does, and every other call with `answer`'s text.
    static func afterHello(
        _ answer: @escaping @Sendable (_ operation: String, _ id: Int) throws -> String,
    ) -> ScriptedTasksApp {
        ScriptedTasksApp { operation, id in
            try operation == "hello" ? helloAnswer(id) : answer(operation, id)
        }
    }

    /// The names of the calls, in order.
    var calls: [String] {
        log.withLock { $0 }
    }

    func answer(to call: Data) async throws -> Data {
        let call = try JSONDecoder().decode(StandInCall.self, from: call)
        log.withLock { $0.append(call.operation) }
        return try Data(answer(call.operation, call.id).utf8)
    }
}

/// What `hello` answers to the call `id`.
func helloAnswer(_ id: Int, folder: String = acmeFolder, api: Int = 1, allowed: Bool = true) -> String {
    """
    {"id":\(id),"ok":true,"result":{"app":"Tasks","version":"0.4.0","api":\(api),"folder":"\(folder)",\
    "allowed":\(allowed)}}
    """
}

/// A call as the program reads it.
struct StandInCall: Decodable {
    let id: Int
    let operation: String
    let arguments: StandInArguments

    enum CodingKeys: String, CodingKey {
        case id
        case operation = "op"
        case arguments = "args"
    }
}

/// Every argument the app sends, in any call.
struct StandInArguments: Decodable, Equatable {
    var id: String?
    var project: String?
    var open: Bool?
    var limit: Int?
    var query: String?
    var minutes: Int?
    var day: String?
    var start: String?
    var note: String?
    var isAgents: Bool?
    var entry: String?
    var remove: Bool?
    var title: String?
    var links: [String]?
    var brief: String?
    var source: String?
    var status: String?
    var solution: String?
    var text: String?
    var problem: Bool?

    enum CodingKeys: String, CodingKey {
        case id, project, open, limit, query, minutes, day, start, note, entry, remove, title, links, brief, source
        case status, solution, text, problem
        case isAgents = "ai"
    }
}

/// One stretch of time on a task of the stand-in.
struct StandInEntry: Encodable, Equatable {
    var id: String
    var day: String
    var start: String
    var minutes: Int
    var kind = "owner"
    var note = ""
}

/// One comment on a task of the stand-in.
struct StandInComment: Encodable, Equatable {
    var id: String
    var text: String
    var kind = "owner"
}

/// One task of the stand-in.
struct StandInTask: Encodable, Equatable {
    var id: String
    var title: String
    var project = "acme-web"
    var status = "todo"
    var links: [String] = []
    var brief = ""
    var solution = ""
    var source = ""
    var time: [StandInEntry] = []
    var comments: [StandInComment] = []
}

/// One project of the stand-in.
struct StandInProject: Encodable, Equatable {
    var slug: String
    var name: String
}

/// The Tasks app's program, in memory: it keeps tasks and answers the calls
/// this app makes as the real one does, see its `help apps`.
final class StandInTasksApp: TasksAppCalling {
    struct State {
        var folder = acmeFolder
        var isAllowed = true
        var projects = [
            StandInProject(slug: "acme-web", name: "Acme web"),
            StandInProject(slug: "globex-api", name: "Globex API"),
        ]
        var tasks = [
            StandInTask(id: "T-1", title: "Fix the footer"),
            StandInTask(id: "T-2", title: "Update the prices", status: "doing"),
            StandInTask(id: "T-3", title: "Order history shows the wrong currency", status: "review"),
            StandInTask(id: "T-4", title: "Old checkout", status: "done"),
            StandInTask(id: "T-5", title: "Nightly import fails", project: "globex-api"),
        ]
        var calls: [StandInCall] = []
        /// The error each call of a name gets, before it does anything or,
        /// for a lost answer, after it.
        var failures: [String: (error: any Error & Sendable, isLost: Bool)] = [:]
    }

    private let state: Mutex<State>

    init(_ state: State = State()) {
        self.state = Mutex(state)
    }

    /// The calls so far, in order.
    var calls: [StandInCall] {
        state.withLock { $0.calls }
    }

    /// The names of the calls but `hello`, in order.
    var operations: [String] {
        calls.map(\.operation).filter { $0 != "hello" }
    }

    /// Changes what the program keeps, as its owner does in the app, and gives what `edit` gives.
    @discardableResult
    func change<Value: Sendable>(_ edit: @Sendable (inout State) -> Value) -> Value {
        state.withLock { edit(&$0) }
    }

    /// Makes the next call of `operation` fail with `error` before it does anything.
    func fail(_ operation: String, with error: any Error & Sendable = IssueTrackerError.unreachable) {
        change { $0.failures[operation] = (error, false) }
    }

    /// Makes the next call of `operation` take effect and lose its answer, as
    /// when the program ends in the middle.
    func loseAnswer(to operation: String) {
        change { $0.failures[operation] = (IssueTrackerError.noAnswer, true) }
    }

    /// The time log of the task `id`, each entry as `h1 2026-01-15 10:00 45 owner Fixed it`.
    func hours(_ id: String) -> [String] {
        state.withLock { state in
            (state.tasks.first { $0.id == id }?.time ?? []).map {
                "\($0.id) \($0.day) \($0.start) \($0.minutes) \($0.kind) \($0.note)"
                    .trimmingCharacters(in: .whitespaces)
            }
        }
    }

    func answer(to call: Data) async throws -> Data {
        let call = try JSONDecoder().decode(StandInCall.self, from: call)
        return try state.withLock { state in
            state.calls.append(call)
            let failure = state.failures.removeValue(forKey: call.operation)
            if let failure, !failure.isLost {
                throw failure.error
            }
            let answer = try state.answer(to: call)
            if let failure {
                throw failure.error
            }
            return answer
        }
    }

    /// The adapter of an account of these tasks, in `project` or in all.
    func tracker(project: String? = nil) throws -> TasksAppTracker {
        try TasksAppTracker(address: acmeTasksAddress, project: project, program: self)
    }
}

/// An answer that says why a call was not done.
struct StandInRefusal: Error {
    let code: String
}

/// What writing time answers.
private struct StandInLogged: Encodable {
    let entry: StandInEntry
    let existed: Bool
}

/// What a creation gives: the task, and whether it was there already.
private struct Creation: Encodable {
    let task: StandInTask
    let existed: Bool
}

private struct Answer<Result: Encodable>: Encodable {
    let id: Int
    let isDone = true
    let result: Result

    enum CodingKeys: String, CodingKey {
        case id, result
        case isDone = "ok"
    }
}

extension StandInTasksApp.State {
    mutating func answer(to call: StandInCall) throws -> Data {
        do {
            return switch call.operation {
            case "hello": Data(helloAnswer(call.id, folder: folder, allowed: isAllowed).utf8)
            case _ where !isAllowed: throw StandInRefusal(code: "disconnected")
            case "projects": try encoded(call, ["projects": projects])
            case "list": try encoded(call, ["tasks": listed(call.arguments)])
            case "search": try encoded(call, ["hits": found(call.arguments)])
            case "get": try encoded(call, ["task": task(call.arguments.id)])
            case "stamp": try encoded(call, ["stamp": stamp])
            default: try write(call)
            }
        } catch let refusal as StandInRefusal {
            return Data(#"{"id":\#(call.id),"ok":false,"code":"\#(refusal.code)","error":"why"}"#.utf8)
        }
    }

    /// Does a call that changes something.
    private mutating func write(_ call: StandInCall) throws -> Data {
        switch call.operation {
        case "create": try encoded(call, creation(of: call.arguments))
        case "logTime": try encoded(call, logged(call.arguments))
        case "editTime": try encoded(call, ["entry": edited(call.arguments)])
        case "update": try encoded(call, ["task": updated(call.arguments)])
        case "comment": try encoded(call, ["task": commented(call.arguments)])
        default: throw StandInRefusal(code: "refused")
        }
    }

    private func encoded(_ call: StandInCall, _ result: some Encodable) throws -> Data {
        try JSONEncoder().encode(Answer(id: call.id, result: result))
    }

    private func task(_ id: String?) throws -> StandInTask {
        guard let task = tasks.first(where: { $0.id == id }) else { throw StandInRefusal(code: "missing") }
        return task
    }

    /// What changes when any task does.
    private var stamp: String {
        tasks.map { "\($0.id) \($0.title) \($0.project) \($0.status) \($0.time.count)" }.joined(separator: "\n")
    }

    private mutating func creation(of arguments: StandInArguments) throws -> Creation {
        let count = tasks.count
        let task = try created(arguments)
        return Creation(task: task, existed: tasks.count == count)
    }

    /// Creates a task to do, or finds the one that was created for the same source.
    private mutating func created(_ arguments: StandInArguments) throws -> StandInTask {
        guard let title = arguments.title, !title.isEmpty else { throw StandInRefusal(code: "invalid") }
        if let source = arguments.source, let same = tasks.first(where: { $0.source == source }) {
            return same
        }
        let task = StandInTask(
            id: "T-\(tasks.count + 1)", title: title, project: arguments.project ?? "", links: arguments.links ?? [],
            brief: arguments.brief ?? "", source: arguments.source ?? "",
        )
        tasks.append(task)
        return task
    }

    /// Sets the title, the status and the solution, each only when it is given.
    private mutating func updated(_ arguments: StandInArguments) throws -> StandInTask {
        guard let index = tasks.firstIndex(where: { $0.id == arguments.id }) else {
            throw StandInRefusal(code: "missing")
        }
        tasks[index].title = arguments.title ?? tasks[index].title
        tasks[index].status = arguments.status ?? tasks[index].status
        tasks[index].solution = arguments.solution.map(tidied) ?? tasks[index].solution
        return tasks[index]
    }

    /// `text` as the program keeps it: no blanks at a line's end or around the whole.
    private func tidied(_ text: String) -> String {
        text.replacing(/[ \t]+\n/, with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Adds a comment, marked when it is about a problem.
    private mutating func commented(_ arguments: StandInArguments) throws -> StandInTask {
        guard let index = tasks.firstIndex(where: { $0.id == arguments.id }) else {
            throw StandInRefusal(code: "missing")
        }
        guard let text = arguments.text.map(tidied), !text.isEmpty else { throw StandInRefusal(code: "invalid") }
        tasks[index].comments.append(StandInComment(
            id: "c\(tasks[index].comments.count + 1)", text: arguments.problem == true ? "Problem: \(text)" : text,
        ))
        return tasks[index]
    }

    /// Writes a stretch of time, or finds the one that is there already.
    private mutating func logged(_ arguments: StandInArguments) throws -> StandInLogged {
        guard let index = tasks.firstIndex(where: { $0.id == arguments.id }) else {
            throw StandInRefusal(code: "missing")
        }
        guard let minutes = arguments.minutes, (1 ... 1440).contains(minutes) else {
            throw StandInRefusal(code: "length")
        }
        let last = tasks[index].time.compactMap { Int($0.id.dropFirst()) }.max() ?? 0
        let entry = StandInEntry(
            id: "h\(last + 1)", day: arguments.day ?? "", start: arguments.start ?? "", minutes: minutes,
            kind: arguments.isAgents == true ? "agent" : "owner", note: arguments.note ?? "",
        )
        let same = tasks[index].time.first {
            $0.day == entry.day && $0.start == entry.start && $0.minutes == minutes && $0.kind == entry.kind
        }
        if same == nil {
            tasks[index].time.append(entry)
        }
        return StandInLogged(entry: same ?? entry, existed: same != nil)
    }

    /// Changes or removes a stretch of time, and gives what is left of it.
    private mutating func edited(_ arguments: StandInArguments) throws -> StandInEntry? {
        guard let index = tasks.firstIndex(where: { $0.id == arguments.id }),
              let place = tasks[index].time.firstIndex(where: { $0.id == arguments.entry })
        else { throw StandInRefusal(code: "missing") }
        if arguments.remove == true {
            tasks[index].time.remove(at: place)
            return nil
        }
        tasks[index].time[place].minutes = arguments.minutes ?? tasks[index].time[place].minutes
        tasks[index].time[place].note = arguments.note ?? tasks[index].time[place].note
        return tasks[index].time[place]
    }

    private func listed(_ arguments: StandInArguments) -> [StandInTask] {
        tasks.filter { task in
            (arguments.project == nil || task.project == arguments.project)
                && (arguments.open != true || !["done", "dropped"].contains(task.status))
        }
    }

    private func found(_ arguments: StandInArguments) -> [StandInTask] {
        let text = arguments.query ?? ""
        return tasks.filter { task in
            (arguments.project == nil || task.project == arguments.project)
                && (task.title.localizedCaseInsensitiveContains(text) || task.id == text.uppercased())
        }
    }
}
