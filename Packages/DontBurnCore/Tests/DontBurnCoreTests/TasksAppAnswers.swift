@testable import DontBurnCore
import Foundation

// What the stand-in for the Tasks app answers, as the real program does.

/// An answer that says why a call was not done.
struct StandInRefusal: Error {
    let code: String
}

/// What a creation gives: the task, and whether it was there already.
private struct Creation: Encodable {
    let task: StandInTask
    let existed: Bool
}

/// What writing time answers.
private struct StandInLogged: Encodable {
    let entry: StandInEntry
    let existed: Bool
    let task: StandInTask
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
        case "addProject": try encoded(call, ["project": project(call.arguments)])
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

    /// The places of the tasks as the program goes through them, by the name of each one's file.
    private var inOrder: [Int] {
        tasks.indices.sorted { "\(tasks[$0].id)." < "\(tasks[$1].id)." }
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

    /// Creates a task, or gives the one of the same source. With days, a task
    /// that has no source yet becomes this one when the ticket or the title is the same.
    private mutating func created(_ arguments: StandInArguments) throws -> StandInTask {
        guard let title = arguments.title, !title.isEmpty else { throw StandInRefusal(code: "invalid") }
        let (project, links) = (arguments.project ?? "", arguments.links ?? [])
        try refuseKeys(in: links)
        let source = arguments.source.map { "This app/\($0)" } ?? ""
        if !source.isEmpty {
            if let same = tasks.first(where: { $0.source == source }) {
                return same
            }
            let free = inOrder.filter { tasks[$0].source.isEmpty }
            let tickets = Set(links.map(TasksApp.target))
            let linked = free.filter { !tickets.isDisjoint(with: tasks[$0].links.map(TasksApp.target)) }
            // The ticket's in any project, and the title's in this one alone.
            let known = linked.first { tasks[$0].project == project } ?? linked.first
                ?? free.first { tasks[$0].project == project && tasks[$0].title == title }
            if arguments.began != nil, let known {
                tasks[known].source = source
                return tasks[known]
            }
        }
        tasks.append(StandInTask(
            id: "T-\(tasks.count + 1)", title: title, project: project, status: arguments.status ?? "todo",
            links: links, brief: arguments.brief ?? "", source: source, began: arguments.began, ended: arguments.ended,
        ))
        return tasks[tasks.count - 1]
    }

    /// Refuses `links` when one looks as if it holds a key.
    private func refuseKeys(in links: [String]) throws {
        guard !links.contains(where: { $0.contains("token=") }) else { throw StandInRefusal(code: "invalid") }
    }

    /// Makes a project, or gives the one of its name, by letters and digits alone, as it is.
    private mutating func project(_ arguments: StandInArguments) throws -> StandInProject {
        guard let name = arguments.name, !name.isEmpty else { throw StandInRefusal(code: "invalid") }
        let bare = { (name: String) in name.lowercased().filter { $0.isLetter || $0.isNumber } }
        if let same = projects.first(where: { [bare($0.slug), bare($0.name)].contains(bare(name)) }) {
            return same
        }
        let slug = name.replacingOccurrences(of: " ", with: "-")
        projects.append(StandInProject(slug: slug, name: name, isPrivate: arguments.isPrivate == true))
        return projects[projects.count - 1]
    }

    /// Sets the title, the project, the status, the solution and the text, each only when it is given, and adds links.
    private mutating func updated(_ arguments: StandInArguments) throws -> StandInTask {
        guard let index = tasks.firstIndex(where: { $0.id == arguments.id }) else {
            throw StandInRefusal(code: "missing")
        }
        try refuseKeys(in: arguments.addedLinks ?? [])
        tasks[index].title = arguments.title ?? tasks[index].title
        tasks[index].project = arguments.project ?? tasks[index].project
        tasks[index].status = arguments.status ?? tasks[index].status
        tasks[index].solution = arguments.solution.map(tidied) ?? tasks[index].solution
        tasks[index].brief = arguments.brief ?? tasks[index].brief
        tasks[index].links += arguments.addedLinks ?? []
        return tasks[index]
    }

    /// `text` as the program keeps it: without what looks like a key, and
    /// with no blanks at a line's end or around the whole.
    private func tidied(_ text: String) -> String {
        text.replacing(/token=\S+/, with: "…").replacing(/[ \t]+\n/, with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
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

    /// The task that takes a stretch of time: the one it names by number, or
    /// else one that has its ticket, whatever the project, or one of the
    /// project that has its title, or a new one in progress.
    private mutating func holder(_ arguments: StandInArguments) throws -> Int {
        if let id = arguments.id {
            guard let index = tasks.firstIndex(where: { $0.id == id }) else { throw StandInRefusal(code: "missing") }
            return index
        }
        let (project, links) = (arguments.project ?? "", arguments.links ?? [])
        let title = arguments.title ?? links.first ?? (arguments.isMeeting == true ? "Meetings" : "Time without a task")
        let known = inOrder.first { !Set(tasks[$0].links).isDisjoint(with: links) }
            ?? inOrder.first { tasks[$0].project == project && tasks[$0].title == title }
        if let known {
            return known
        }
        tasks.append(StandInTask(
            id: "T-\(tasks.count + 1)", title: title, project: project, status: "doing", links: links,
        ))
        return tasks.count - 1
    }

    /// Writes a stretch of time, or finds the one that is there already, and gives it with its task.
    private mutating func logged(_ arguments: StandInArguments) throws -> StandInLogged {
        let index = try holder(arguments)
        guard let minutes = arguments.minutes, (1 ... 1440).contains(minutes) else {
            throw StandInRefusal(code: "length")
        }
        let last = tasks[index].time.compactMap { Int($0.id.dropFirst()) }.max() ?? 0
        let entry = StandInEntry(
            id: "h\(last + 1)", day: arguments.day ?? "", start: arguments.start ?? "", minutes: minutes,
            kind: arguments.isAgents == true ? "agent" : "owner", note: tidied(arguments.note ?? ""),
        )
        let same = tasks[index].time.first {
            $0.day == entry.day && $0.start == entry.start && $0.minutes == minutes && $0.kind == entry.kind
        }
        if same == nil {
            tasks[index].time.append(entry)
        }
        return StandInLogged(entry: same ?? entry, existed: same != nil, task: tasks[index])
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
        tasks[index].time[place].note = arguments.note.map(tidied) ?? tasks[index].time[place].note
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
                && (task.title.localizedCaseInsensitiveContains(text) || task.id == text.uppercased()
                    || task.source.contains(text) || task.links.contains(text))
        }
    }
}
