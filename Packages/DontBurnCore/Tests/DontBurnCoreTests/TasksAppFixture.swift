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
    let arguments: Arguments

    enum CodingKeys: String, CodingKey {
        case id
        case operation = "op"
        case arguments = "args"
    }

    /// Every argument the app sends, in any call.
    struct Arguments: Decodable, Equatable {
        var id: String?
        var project: String?
        var open: Bool?
        var limit: Int?
        var query: String?
    }
}

/// One task of the stand-in.
struct StandInTask: Encodable, Equatable {
    var id: String
    var title: String
    var project = "acme-web"
    var status = "todo"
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

    /// Changes what the program keeps, as its owner does in the app.
    func change(_ edit: @Sendable (inout State) -> Void) {
        state.withLock { edit(&$0) }
    }

    func answer(to call: Data) async throws -> Data {
        let call = try JSONDecoder().decode(StandInCall.self, from: call)
        return try state.withLock { state in
            state.calls.append(call)
            return try state.answer(to: call)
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

private struct Answer<Result: Encodable>: Encodable {
    let id: Int
    var ok = true // swiftlint:disable:this identifier_name
    let result: Result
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
            default: throw StandInRefusal(code: "refused")
            }
        } catch let refusal as StandInRefusal {
            return Data(#"{"id":\#(call.id),"ok":false,"code":"\#(refusal.code)","error":"why"}"#.utf8)
        }
    }

    private func encoded(_ call: StandInCall, _ result: some Encodable) throws -> Data {
        try JSONEncoder().encode(Answer(id: call.id, result: result))
    }

    private func task(_ id: String?) throws -> StandInTask {
        guard let task = tasks.first(where: { $0.id == id }) else { throw StandInRefusal(code: "missing") }
        return task
    }

    private func listed(_ arguments: StandInCall.Arguments) -> [StandInTask] {
        tasks.filter { task in
            (arguments.project == nil || task.project == arguments.project)
                && (arguments.open != true || !["done", "dropped"].contains(task.status))
        }
    }

    private func found(_ arguments: StandInCall.Arguments) -> [StandInTask] {
        let text = arguments.query ?? ""
        return tasks.filter { task in
            (arguments.project == nil || task.project == arguments.project)
                && (task.title.localizedCaseInsensitiveContains(text) || task.id == text.uppercased())
        }
    }
}
